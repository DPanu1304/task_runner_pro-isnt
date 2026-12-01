#include "daemon.h"

#include <cctype>
#include <cerrno>
#include <climits>
#include <csignal>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <sstream>
#include <string>
#include <utility>
#include <vector>

#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <sys/prctl.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <unistd.h>
#include <arpa/inet.h>

#include "config.h"
#include "ipc.h"
#include "job.h"
#include "job_registry.h"
#include "job_runner.h"
#include "persistence.h"
#include "log.h"

namespace {

volatile std::sig_atomic_t g_stop = 0;
void on_signal(int) { g_stop = 1; }

// Presupuesto de descriptores del daemon; evita agotar la tabla del proceso.
constexpr rlim_t kMaxOpenFds = 256;

void apply_descriptor_limit() {
    struct rlimit rl{};
    if (::getrlimit(RLIMIT_NOFILE, &rl) != 0) return;
    rlim_t target = kMaxOpenFds;
    if (rl.rlim_max != RLIM_INFINITY && rl.rlim_max < target) target = rl.rlim_max;
    if (rl.rlim_cur <= target) return;
    rl.rlim_cur = target;
    if (::setrlimit(RLIMIT_NOFILE, &rl) != 0) {
        std::fprintf(stderr, "[daemon] setrlimit(NOFILE) fallo: %s\n",
                     std::strerror(errno));
        return;
    }
    std::fprintf(stderr, "[daemon] limite de descriptores: %lu\n",
                 static_cast<unsigned long>(target));
    logger::info(-1, "descriptor limit applied: " + std::to_string(target));
}

void apply_subreaper() {
#ifdef PR_SET_CHILD_SUBREAPER
    if (::prctl(PR_SET_CHILD_SUBREAPER, 1, 0, 0, 0) == -1) {
        logger::warn(-1, "prctl(PR_SET_CHILD_SUBREAPER) fallo: " +
                         std::string(std::strerror(errno)));
        return;
    }
    logger::info(-1, "child subreaper enabled");
#endif
}

std::int64_t now_ns() {
    struct timespec ts; clock_gettime(CLOCK_MONOTONIC, &ts);
    return (std::int64_t)ts.tv_sec * 1'000'000'000LL + (std::int64_t)ts.tv_nsec;
}

std::vector<std::string> split_tabs(const std::string& s) {
    std::vector<std::string> out;
    std::size_t start = 0;
    for (std::size_t i = 0; i <= s.size(); ++i) {
        if (i == s.size() || s[i] == '\t') {
            std::string tok = s.substr(start, i - start);
            while (!tok.empty() && (tok.back() == '\n' || tok.back() == '\r'))
                tok.pop_back();
            out.push_back(tok);
            start = i + 1;
        }
    }
    return out;
}

std::string state_line(const Job& j) {
    std::ostringstream o;
    o << "id=" << j.id
      << " state=" << job_state_to_string(j.state)
      << " received_at_ns=" << j.received_at_ns
      << " started_at_ns="  << j.started_at_ns
      << " finished_at_ns=" << j.finished_at_ns
      << " cmd=" << j.command
      << " pid=" << j.pid
      << " exit=" << j.exit_code;
    if (j.term_signal) o << " signal=" << j.term_signal;
    if (!j.note.empty()) o << " note=" << j.note;
    return o.str();
}

Job* find_active_duplicate(JobRegistry& reg, const std::string& command,
                           const std::vector<std::string>& args) {
    for (Job* j : reg.all()) {
        if (j->state != JobState::QUEUED && j->state != JobState::RUNNING)
            continue;
        if (j->command == command && j->args == args) return j;
    }
    return nullptr;
}

bool try_spawn(JobRegistry& reg, Job& job) {
    (void)reg;
    job.started_at_ns = now_ns();
    if (!job_runner::spawn(job)) {
        job.state = JobState::FAILED;
        job.note  = "spawn failed";
        return false;
    }
    return true;
}

bool parse_job_id(const std::string& s, int& id) {
    if (s.empty()) return false;
    errno = 0;
    char* end = nullptr;
    const long v = std::strtol(s.c_str(), &end, 10);
    if (errno != 0 || end == s.c_str() || *end != '\0') return false;
    if (v <= 0 || v > INT_MAX) return false;
    id = static_cast<int>(v);
    return true;
}

bool parse_ipv4(const std::string& s, struct in_addr& out) {
    return ::inet_pton(AF_INET, s.c_str(), &out) == 1;
}

// Acepta un prefijo de versión "vN\t" al inicio de la petición. Sin prefijo
// se asume la versión actual por compatibilidad. Devuelve la petición sin el
// prefijo o deja en err el error de versión incompatible.
std::string strip_protocol_version(const std::string& line, std::string& err) {
    const auto tab = line.find('\t');
    const std::string token =
        line.substr(0, tab == std::string::npos ? line.size() : tab);
    if (token.size() >= 2 && token[0] == 'v') {
        bool all_digits = true;
        for (std::size_t i = 1; i < token.size(); ++i) {
            if (!std::isdigit(static_cast<unsigned char>(token[i]))) {
                all_digits = false;
                break;
            }
        }
        if (all_digits) {
            const std::string expected =
                "v" + std::to_string(ipc::kProtocolVersion);
            if (token != expected) {
                err = "ERR protocol: unsupported version '" + token +
                      "' (supported=" + std::to_string(ipc::kProtocolVersion) +
                      "); action: use " + expected + "\n";
                return "";
            }
            if (tab == std::string::npos) return "";
            return line.substr(tab + 1);
        }
    }
    return line;
}

// Una entrada de allowed_ips puede ser una IPv4 exacta o una red CIDR
// (por ejemplo 192.168.1.0/24). Devuelve false si la entrada es inválida.
bool ip_matches(const std::string& client_ip, const std::string& entry) {
    const auto slash = entry.find('/');
    if (slash == std::string::npos) return entry == client_ip;

    const std::string net_str    = entry.substr(0, slash);
    const std::string prefix_str = entry.substr(slash + 1);
    if (prefix_str.empty()) return false;

    errno = 0;
    char* end = nullptr;
    const long prefix = std::strtol(prefix_str.c_str(), &end, 10);
    if (errno != 0 || end == prefix_str.c_str() || *end != '\0' ||
        prefix < 0 || prefix > 32) return false;

    struct in_addr net{};
    struct in_addr client{};
    if (!parse_ipv4(net_str, net) || !parse_ipv4(client_ip, client)) return false;

    const std::uint32_t mask = prefix == 0
        ? 0u
        : (0xFFFFFFFFu << (32 - static_cast<unsigned>(prefix)));
    return (::ntohl(net.s_addr) & mask) == (::ntohl(client.s_addr) & mask);
}

std::string handle_request(JobRegistry& reg,
                           std::string line,
                           bool& shutdown_flag,
                           const std::string& data_dir) {
    while (!line.empty() && (line.back() == '\n' || line.back() == '\r'))
        line.pop_back();

    std::string version_error;
    line = strip_protocol_version(line, version_error);
    if (!version_error.empty()) return version_error;

    if (line.empty())
        return "ERR request: empty message; action: send VERB[\\targs...]\n";

    const auto parts = split_tabs(line);
    const std::string& verb = parts[0];
    if (verb.empty())
        return "ERR request: missing operation; action: send VERB[\\targs...]\n";

    if (verb == "PING") return "OK pong\n";

    if (verb == "SUBMIT") {
        if (parts.size() < 2 || parts[1].empty())
            return "ERR submit: missing command; action: send SUBMIT <command> [args...]\n";
        if (parts[1].size() > kMaxCommandLen) {
            logger::warn(-1, "rejected SUBMIT: command exceeds 1024 bytes");
            return "ERR submit: command exceeds 1024 bytes; action: shorten the command\n";
        }
        if (parts.size() - 2 > kMaxArgs) {
            logger::warn(-1, "rejected SUBMIT: more than 256 arguments");
            return "ERR submit: more than 256 arguments; action: reduce the argument count\n";
        }

        // ADR-0006: idempotencia temporal. Si ya hay un trabajo activo con el
        // mismo comando y argumentos, devolver su ID en lugar de crear otro.
        std::vector<std::string> args(parts.begin() + 2, parts.end());
        if (Job* existing = find_active_duplicate(reg, parts[1], args)) {
            std::ostringstream o;
            o << "OK id=" << existing->id
              << " state=" << job_state_to_string(existing->state)
              << " duplicate=1\n";
            return o.str();
        }

        const bool can_spawn = reg.can_spawn();
        const bool queue_ok  = reg.queue_has_space();

        if (!can_spawn && !queue_ok) {
            logger::warn(-1, "rejected SUBMIT: queue full (max_queue_size=" +
                             std::to_string(reg.max_queue_size()) +
                             ", running=" + std::to_string(reg.count_running()) +
                             ", queued=" + std::to_string(reg.count_queued()) + ")");
            std::ostringstream o;
            o << "ERR queue full (max_queue_size=" << reg.max_queue_size()
              << ", running=" << reg.count_running()
              << ", queued="  << reg.count_queued()
              << "); action: retry later or increase max_queue_size\n";
            return o.str();
        }

        Job job{};
        job.id             = reg.next_id();
        job.command        = parts[1];
        job.args           = std::move(args);
        job.received_at_ns = now_ns();

        if (can_spawn) {
            try_spawn(reg, job);
            logger::info(job.id, "submitted (RUNNING) cmd=" + job.command);
            std::ostringstream o;
            o << "OK id=" << job.id << " pid=" << job.pid
              << " state=" << job_state_to_string(job.state) << "\n";
            reg.add(std::move(job));
            save_state(reg, data_dir);
            return o.str();
        } else {
            job.state = JobState::QUEUED;
            const int id = job.id;
            reg.add(std::move(job));
            reg.enqueue(id);
            logger::info(id, "submitted (QUEUED) cmd=" + job.command);
            save_state(reg, data_dir);
            std::ostringstream o;
            o << "OK id=" << id << " state=QUEUED\n";
            return o.str();
        }
    }

    if (verb == "STATUS") {
        if (parts.size() < 2 || parts[1].empty())
            return "ERR status: missing job id; action: send STATUS <id>\n";
        int id = 0;
        if (!parse_job_id(parts[1], id))
            return "ERR status: invalid job id '" + parts[1] +
                   "'; action: use a positive numeric id\n";
        job_runner::reap_finished(reg);
        Job* j = reg.find(id);
        if (!j)
            return "ERR status: job " + std::to_string(id) +
                   " not found; action: check the id with LIST\n";
        std::ostringstream o;
        o << "OK\n" << state_line(*j) << "\n";
        if (!j->stdout_data.empty()) o << "--stdout--\n" << j->stdout_data;
        if (!j->stderr_data.empty()) o << "--stderr--\n" << j->stderr_data;
        return o.str();
    }

    if (verb == "LIST") {
        job_runner::reap_finished(reg);
        std::vector<Job*> rows;
        if (parts.size() >= 2 && !parts[1].empty()) {
            JobState s;
            const std::string& f = parts[1];
            if      (f == "QUEUED")    s = JobState::QUEUED;
            else if (f == "RUNNING")   s = JobState::RUNNING;
            else if (f == "SUCCEEDED") s = JobState::SUCCEEDED;
            else if (f == "FAILED")    s = JobState::FAILED;
            else if (f == "CANCELED")  s = JobState::CANCELED;
            else
                return "ERR list: invalid state filter '" + f +
                       "'; action: use QUEUED, RUNNING, SUCCEEDED, FAILED or CANCELED\n";
            rows = reg.by_state(s);
        } else {
            rows = reg.all();
        }
        std::ostringstream o;
        o << "OK count=" << rows.size() << "\n";
        for (Job* j : rows) o << state_line(*j) << "\n";
        return o.str();
    }

    if (verb == "CANCEL") {
        if (parts.size() < 2 || parts[1].empty())
            return "ERR cancel: missing job id; action: send CANCEL <id>\n";
        int id = 0;
        if (!parse_job_id(parts[1], id))
            return "ERR cancel: invalid job id '" + parts[1] +
                   "'; action: use a positive numeric id\n";
        Job* j = reg.find(id);
        if (!j)
            return "ERR cancel: job " + std::to_string(id) +
                   " not found; action: check the id with LIST\n";

        if (j->state == JobState::QUEUED) {
            j->state = JobState::CANCELED;
            j->note  = "canceled while queued";
            logger::warn(j->id, "cancel while QUEUED -> CANCELED");
            save_state(reg, data_dir);
            return "OK cancel requested (QUEUED)\n";
        }
        if (j->state != JobState::RUNNING)
            return "ERR cancel: job " + std::to_string(id) +
                   " is already terminal; action: no cancellation needed\n";
        if (!job_runner::request_cancel(*j))
            return "ERR cancel: could not signal job " + std::to_string(id) +
                   "; action: check its state with STATUS\n";
        logger::warn(j->id, "cancel while RUNNING (SIGTERM)");
        return "OK cancel requested (RUNNING)\n";
    }

    if (verb == "HEALTH") {
        job_runner::reap_finished(reg);
        std::ostringstream o;
        o << "OK\n"
          << "service=active\n"
          << "running="   << reg.count_running() << "\n"
          << "queued="    << reg.count_queued()  << "\n"
          << "succeeded=" << reg.by_state(JobState::SUCCEEDED).size() << "\n"
          << "failed="    << reg.by_state(JobState::FAILED).size()    << "\n"
          << "canceled="  << reg.by_state(JobState::CANCELED).size()  << "\n"
          << "max_workers="    << reg.max_workers()    << "\n"
          << "max_queue_size=" << reg.max_queue_size() << "\n";
        for (const auto& e : logger::recent_errors(5))
            o << "recent_error=" << e << "\n";
        return o.str();
    }

    if (verb == "SHUTDOWN") {
        shutdown_flag = true;
        logger::info(-1, "shutdown requested");
        return "OK shutting down\n";
    }

    return "ERR " + verb +
           ": unknown operation; action: use PING, SUBMIT, STATUS, LIST, CANCEL, HEALTH or SHUTDOWN\n";
}

void check_timeouts(JobRegistry& reg, int max_timeout_sec,
                    const std::string& data_dir) {
    if (max_timeout_sec <= 0) return;
    const std::int64_t now = now_ns();
    for (Job* j : reg.by_state(JobState::RUNNING)) {
        if (j->started_at_ns <= 0) continue;
        const std::int64_t elapsed_s =
            (now - j->started_at_ns) / 1'000'000'000LL;
        if (elapsed_s > max_timeout_sec) {
            logger::warn(j->id, "timeout exceeded, killing");
            job_runner::request_cancel(*j);
            j->note = "timeout exceeded";
            save_state(reg, data_dir);
        }
    }
}

} // namespace

int run_daemon() {
    const Config cfg = load_config("config.json");
    logger::init(cfg.log_file);
    apply_descriptor_limit();
    apply_subreaper();
    job_runner::set_output_limit(
        cfg.max_output_bytes > 0
            ? static_cast<std::size_t>(cfg.max_output_bytes)
            : 0);
    logger::info(-1, "daemon starting");
    std::fprintf(stderr,
        "[daemon] config: max_workers=%d, max_queue_size=%d, "
        "max_timeout_sec=%d, max_output_bytes=%d, socket=%s\n",
        cfg.max_workers, cfg.max_queue_size, cfg.max_timeout_sec,
        cfg.max_output_bytes, cfg.socket_path.c_str());

    if (cfg.port <= 0 || cfg.port > 65535) {
        std::fprintf(stderr,
            "[daemon] config: port inválido %d; action: usa un puerto 1-65535\n",
            cfg.port);
        logger::error(-1, "invalid port " + std::to_string(cfg.port));
        return 2;
    }
    if (cfg.data_dir.empty()) {
        std::fprintf(stderr,
            "[daemon] config: data_dir vacío; action: indica un directorio\n");
        logger::error(-1, "empty data_dir");
        return 2;
    }

    const int listen_fd = ipc::listen_tcp(cfg.bind_ip, cfg.port);
    if (listen_fd < 0) {
        std::fprintf(stderr,
            "[daemon] listen: no se pudo escuchar en %s:%d: %s; "
            "action: revisa bind_ip/port y que el puerto esté libre\n",
            cfg.bind_ip.c_str(), cfg.port, std::strerror(errno));
        return 2;
    }
    std::signal(SIGINT,  on_signal);
    std::signal(SIGTERM, on_signal);
    std::signal(SIGPIPE, SIG_IGN);

    JobRegistry reg;
    reg.set_limits(cfg.max_workers, cfg.max_queue_size);
    const bool loaded = load_state(reg, cfg.data_dir);
    if (loaded) {
        logger::info(-1, "state recovered from disk");
        for (Job* j : reg.by_state(JobState::FAILED)) {
            if (j->note == "interrupted by restart") {
                logger::warn(j->id, "recovered: RUNNING -> FAILED (interrupted by restart)");
            }
        }
    }

    std::fprintf(stderr, "[daemon] escuchando en %s:%d (pid=%d)\n",
                 cfg.bind_ip.c_str(), cfg.port, (int)::getpid());

    bool shutdown_flag = false;

    while (!g_stop && !shutdown_flag) {
        job_runner::reap_finished(reg);
        job_runner::escalate_cancels(reg);
        check_timeouts(reg, cfg.max_timeout_sec, cfg.data_dir);
        save_state(reg, cfg.data_dir);

        while (reg.can_spawn()) {
            const int next_id = reg.dequeue_next();
            if (next_id < 0) break;
            Job* j = reg.find(next_id);
            if (!j) continue;
            try_spawn(reg, *j);
        }

        struct pollfd pfd{ listen_fd, POLLIN, 0 };
        const int rv = ::poll(&pfd, 1, 100);
        if (rv <= 0) continue;

        struct sockaddr_in client_addr{};
        socklen_t client_len = sizeof(client_addr);
        const int cfd = ::accept(listen_fd, (struct sockaddr*)&client_addr, &client_len);
        if (cfd < 0) {
            if (errno == EINTR) continue;
            if (errno == EMFILE || errno == ENFILE) {
                std::fprintf(stderr,
                    "[daemon] accept: limite de descriptores alcanzado: %s\n",
                    std::strerror(errno));
                logger::warn(-1, "accept failed: descriptor limit reached");
                ::usleep(100 * 1000);  // backpressure antes de reintentar
                continue;
            }
            break;
        }
        ::fcntl(cfd, F_SETFD, FD_CLOEXEC);

        // --- Whitelist (RF-20) ---
        char client_ip[INET_ADDRSTRLEN] = {0};
        ::inet_ntop(AF_INET, &client_addr.sin_addr, client_ip, sizeof(client_ip));
        std::string ip_str(client_ip);
        
        bool allowed = cfg.allowed_ips.empty(); // si está vacío, permite todo (para tests)
        for (const auto& allowed_ip : cfg.allowed_ips) {
            if (ip_matches(ip_str, allowed_ip)) { allowed = true; break; }
        }
        
        if (!allowed) {
            // Consumir la petición antes de cerrar para que el cliente pueda
            // recibir el error sin un RST por datos pendientes.
            (void)ipc::recv_line(cfd);
            std::fprintf(stderr, "[daemon] ACCESO DENEGADO desde %s\n", ip_str.c_str());
            logger::warn(-1, "acceso denegado desde " + ip_str);
            ipc::send_all(cfd, "ERR access denied from " + ip_str +
                               "; action: add this IP to allowed_ips\n");
            ::close(cfd);
            continue;
        }

        bool too_long = false;
        bool complete = false;
        std::string req = ipc::recv_line(cfd, ipc::kMaxLineBytes,
                                         &too_long, &complete);
        if (too_long) {
            logger::warn(-1, "rejected request: line exceeds 65536 bytes");
            ipc::send_all(cfd,
                "ERR request: line exceeds 65536 bytes; action: send a shorter request\n");
            ::close(cfd);
            continue;
        }
        if (!complete) {
            // El cliente se desconectó antes del '\n': la petición parcial
            // se descarta y no debe tener efecto alguno.
            if (req.empty())
                logger::warn(-1, "client disconnected without a request");
            else
                logger::warn(-1,
                             "rejected request: incomplete message (no newline)");
            ipc::send_all(cfd,
                "ERR request: incomplete message; action: terminate requests with newline\n");
            ::close(cfd);
            continue;
        }
        const std::string resp = handle_request(reg, req, shutdown_flag, cfg.data_dir);
        if (!ipc::send_all(cfd, resp))
            logger::warn(-1, "client disconnected before receiving response");
        ::close(cfd);
    }

    for (Job* j : reg.by_state(JobState::RUNNING))
        job_runner::request_cancel(*j);

    // Confirmar el reaping tras completar el escalamiento real SIGTERM -> SIGKILL:
    // esperamos al deadline de gracia mas un margen para el propio SIGKILL y waitpid.
    constexpr int kReapMarginMs = 2000;
    const std::int64_t shutdown_deadline_ns =
        now_ns() + static_cast<std::int64_t>(
                       job_runner::kCancelGraceMs + kReapMarginMs) * 1'000'000LL;
    while (reg.count_running() > 0 && now_ns() < shutdown_deadline_ns) {
        job_runner::reap_finished(reg);
        job_runner::escalate_cancels(reg);
        if (reg.count_running() == 0) break;
        ::usleep(50 * 1000);
    }
    job_runner::reap_finished(reg);
    save_state(reg, cfg.data_dir);

    logger::info(-1, "daemon stopping");
    logger::close();
    ::close(listen_fd);
    ::unlink(cfg.socket_path.c_str());
    std::fprintf(stderr, "[daemon] bye\n");
    return 0;
}

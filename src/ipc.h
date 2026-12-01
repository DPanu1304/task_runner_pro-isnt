#ifndef IPC_H
#define IPC_H
#include <cstddef>
#include <string>
namespace ipc {
// Tamaño máximo de una línea de petición de red, incluido el '\n' final.
constexpr std::size_t kMaxLineBytes = 64 * 1024;
// Máximo de clientes pendientes en la cola del listener (backpressure).
constexpr int kMaxConcurrentClients = 64;
// Versión del protocolo de peticiones (prefijo opcional "vN\t").
constexpr int kProtocolVersion = 1;

int listen_unix(const std::string& path);
int connect_unix(const std::string& path);
bool send_all(int fd, const std::string& data);
std::string recv_all(int fd);       // hasta EOF (cliente -> daemon ha cerrado)
// Hasta '\n' o hasta max_bytes. *complete indica si se recibió el '\n'.
// Si no llega '\n' dentro del límite, pone *too_long = true y devuelve lo
// leído hasta ese momento.
std::string recv_line(int fd, std::size_t max_bytes = kMaxLineBytes,
                      bool* too_long = nullptr, bool* complete = nullptr);
std::string default_socket_path();

// Funciones nuevas para TCP (Hito 3)
int listen_tcp(const std::string& ip, int port);
int connect_tcp(const std::string& host, int port);
}
#endif

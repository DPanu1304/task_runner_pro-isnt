#include <cstdlib>

#include <unistd.h>

int main(int argc, char** argv) {
    unsigned seconds = 120;
    if (argc > 1) seconds = static_cast<unsigned>(std::strtoul(argv[1], nullptr, 10));

    const pid_t child = ::fork();
    if (child < 0) return 2;
    if (child == 0) ::_exit(0);

    ::sleep(seconds);
    return 0;
}

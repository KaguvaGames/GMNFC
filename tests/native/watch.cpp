// Prints what the real PC/SC service of this machine tells for some seconds:  watch [seconds]
// Reads the tag's first pages when there is one. Writes nothing.
#include "nfc_reader.h"

#include <chrono>
#include <cstdio>
#include <cstdlib>

int main(int argc, char** argv)
{
    gmnfc::Worker* worker = nullptr;
    gmnfc::Worker w(gmnfc::make_backend(), [&](const std::string& s) {
        printf("%s\n", s.c_str());
        const size_t at = s.find("\"what\":\"tag\",\"tag\":");
        if (at != std::string::npos) worker->request(1, "pages_read", atoi(s.c_str() + at + 19), 0, 8, "");
    });
    worker = &w;
    w.start(250);
    std::this_thread::sleep_for(std::chrono::seconds(argc > 1 ? atoi(argv[1]) : 20));
    for (const std::string& r : w.readers()) printf("reader: %s\n", r.c_str());
    w.stop();
}

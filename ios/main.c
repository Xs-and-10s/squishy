// The whole app is the Odin static library (libsquishy.a). This file only
// exists because an Xcode app target needs a C `main`.
extern int squishy_main(int argc, char *argv[]);

int main(int argc, char *argv[]) {
    return squishy_main(argc, argv);
}

extern "C"
{

int _write(int file, char *ptr, int len)
{
    return len;
}

int _read(int file, char *ptr, int len)
{
    return 0;
}

int _close(int file)
{
    return -1;
}

int _lseek(int file, int ptr, int dir)
{
    return 0;
}

int _fstat(int file, void *st)
{
    return 0;
}

int _isatty(int file)
{
    return 1;
}

void _exit(int status)
{
    while (1)
    {
    }
}

int _kill(int pid, int sig)
{
    return -1;
}

int _getpid(void)
{
    return 1;
}

// Called by __libc_init_array(). Normally provided by crti.o, which is not
// linked because of -nostartfiles.
void _init(void)
{
}

void _fini(void)
{
}

}
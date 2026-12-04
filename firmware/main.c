/*
 * main.c - WHEEL OS (bare metal) interactive serial shell
 *
 * 115200 8N1. Prints the boot banner, then runs a small REPL:
 *   help         list commands
 *   sw           print the slide-switch register in hex
 *   led <hex>    write a 16-bit hex value to the LEDs (e.g. "led A5A5")
 *
 * Line editing: characters are echoed as typed, Backspace/DEL erases, and a
 * line ends on CR or LF (a CR LF pair counts as one line ending).
 */
#include "wheel.h"

#define LINE_MAX 64

/* ---- UART -------------------------------------------------------------- */

static void uart_putc(char c)
{
    while (UART_STATUS & UART_STATUS_TX_BUSY)
        ;
    UART_TXDATA = (uint32_t)(unsigned char)c;
}

static void uart_puts(const char *s)
{
    while (*s) {
        if (*s == '\n')
            uart_putc('\r');
        uart_putc(*s++);
    }
}

char uart_getchar(void)
{
    while (!(UART_STATUS & UART_STATUS_RX_VALID))
        ;
    return (char)UART_RXDATA;       /* reading RX_DATA consumes the byte */
}

static void uart_puthex(uint32_t v, int digits)
{
    static const char hex[] = "0123456789ABCDEF";
    for (int shift = (digits - 1) * 4; shift >= 0; shift -= 4)
        uart_putc(hex[(v >> shift) & 0xF]);
}

/* ---- small string helpers (no libc) ------------------------------------- */

static int str_eq(const char *a, const char *b)
{
    while (*a && *a == *b) {
        a++;
        b++;
    }
    return *a == *b;
}

static const char *skip_spaces(const char *s)
{
    while (*s == ' ' || *s == '\t')
        s++;
    return s;
}

/* Parse 1..8 hex digits with optional 0x prefix. Returns 0 on success. */
static int parse_hex(const char *s, uint32_t *out)
{
    uint32_t v = 0;
    int n = 0;

    if (s[0] == '0' && (s[1] == 'x' || s[1] == 'X'))
        s += 2;
    for (; *s && *s != ' ' && *s != '\t'; s++, n++) {
        char c = *s;
        uint32_t d;
        if (c >= '0' && c <= '9')      d = (uint32_t)(c - '0');
        else if (c >= 'a' && c <= 'f') d = (uint32_t)(c - 'a' + 10);
        else if (c >= 'A' && c <= 'F') d = (uint32_t)(c - 'A' + 10);
        else return -1;
        if (n == 8)
            return -1;
        v = (v << 4) | d;
    }
    if (n == 0 || *skip_spaces(s) != '\0')
        return -1;
    *out = v;
    return 0;
}

/* ---- line input ---------------------------------------------------------- */

static int read_line(char *buf, int max)
{
    static char last_eol = 0;
    int len = 0;

    for (;;) {
        char c = uart_getchar();

        if (c == '\r' || c == '\n') {
            /* second half of a CR LF / LF CR pair: not a new line */
            if (len == 0 && last_eol && c != last_eol) {
                last_eol = 0;
                continue;
            }
            last_eol = c;
            uart_puts("\n");
            buf[len] = '\0';
            return len;
        }
        last_eol = 0;

        if (c == '\b' || c == 0x7F) {           /* Backspace / DEL */
            if (len > 0) {
                len--;
                uart_puts("\b \b");
            }
        } else if (c >= ' ' && c <= '~') {      /* printable */
            if (len < max - 1) {
                buf[len++] = c;
                uart_putc(c);
            } else {
                uart_putc('\a');                /* line full: bell */
            }
        }
        /* other control characters are ignored */
    }
}

/* ---- commands ------------------------------------------------------------ */

static void cmd_help(const char *arg);
static void cmd_sw(const char *arg);
static void cmd_led(const char *arg);

struct command {
    const char *name;
    const char *usage;
    void (*fn)(const char *arg);
};

static const struct command commands[] = {
    { "help", "help        list commands",            cmd_help },
    { "sw",   "sw          show switch state (hex)",  cmd_sw   },
    { "led",  "led <hex>   set LEDs, e.g. led A5A5",  cmd_led  },
};
#define N_COMMANDS (sizeof(commands) / sizeof(commands[0]))

static void cmd_help(const char *arg)
{
    (void)arg;
    uart_puts("Commands:\n");
    for (unsigned i = 0; i < N_COMMANDS; i++) {
        uart_puts("  ");
        uart_puts(commands[i].usage);
        uart_puts("\n");
    }
}

static void cmd_sw(const char *arg)
{
    (void)arg;
    uart_puts("SW = 0x");
    uart_puthex(GPIO_SW & 0xFFFF, 4);
    uart_puts("\n");
}

static void cmd_led(const char *arg)
{
    uint32_t v;

    if (*arg == '\0') {
        uart_puts("usage: led <hex>   (0 - FFFF)\n");
        return;
    }
    if (parse_hex(arg, &v) != 0 || v > 0xFFFF) {
        uart_puts("error: expected a hex value 0 - FFFF\n");
        return;
    }
    GPIO_LED = v;
    uart_puts("LED = 0x");
    uart_puthex(v, 4);
    uart_puts("\n");
}

static void execute(char *line)
{
    char *cmd = (char *)skip_spaces(line);
    char *arg = cmd;

    if (*cmd == '\0')
        return;

    /* split "cmd args" in place */
    while (*arg && *arg != ' ' && *arg != '\t')
        arg++;
    if (*arg)
        *arg++ = '\0';
    arg = (char *)skip_spaces(arg);

    for (unsigned i = 0; i < N_COMMANDS; i++) {
        if (str_eq(cmd, commands[i].name)) {
            commands[i].fn(arg);
            return;
        }
    }
    uart_puts("unknown command: ");
    uart_puts(cmd);
    uart_puts("  (type 'help')\n");
}

/* ---- main ---------------------------------------------------------------- */

int main(void)
{
    char line[LINE_MAX];

    uart_puts("WHEEL OS Booting...\n");
    uart_puts("Type 'help' for a list of commands.\n");

    for (;;) {
        uart_puts("wheel> ");
        read_line(line, LINE_MAX);
        execute(line);
    }

    return 0;
}

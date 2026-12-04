/*
 * main.c - WHEEL OS (bare metal): standalone VGA + PS/2 keyboard shell
 *
 * Output goes to the 80x30 VGA text console (and is mirrored to the UART,
 * 115200 8N1, for debugging). Input comes from the PS/2 keyboard (USB
 * keyboard on the Nexys A7 "USB HOST" port) or from the UART.
 *
 * Commands:
 *   help         list commands
 *   sw           print the slide-switch register in hex
 *   led <hex>    write a 16-bit hex value to the LEDs (e.g. "led A5A5")
 *   clear        clear the screen
 *
 * Line editing: characters are echoed as typed, Backspace erases, Enter (or
 * CR / LF / CR LF on the UART) runs the line.
 */
#include "wheel.h"

#define LINE_MAX 64

/* ======================================================================== */
/* UART (debug mirror / secondary input)                                     */
/* ======================================================================== */

static void uart_putc(char c)
{
    while (UART_STATUS & UART_STATUS_TX_BUSY)
        ;
    UART_TXDATA = (uint32_t)(unsigned char)c;
}

static int uart_try_getc(char *c)
{
    if (!(UART_STATUS & UART_STATUS_RX_VALID))
        return 0;
    *c = (char)UART_RXDATA;             /* reading RX_DATA consumes the byte */
    return 1;
}

char uart_getchar(void)
{
    char c;
    while (!uart_try_getc(&c))
        ;
    return c;
}

/* ======================================================================== */
/* VGA text console                                                          */
/* ======================================================================== */

static int vga_col, vga_row;

static void vga_update_cursor(void)
{
    VGA_CURSOR_X = (uint32_t)vga_col;
    VGA_CURSOR_Y = (uint32_t)vga_row;
}

static void vga_clear(void)
{
    for (int i = 0; i < VGA_COLS * VGA_ROWS / 4; i++)
        VGA_TEXT32[i] = 0x20202020u;            /* four spaces */
    vga_col = 0;
    vga_row = 0;
    vga_update_cursor();
}

/* Move every row up by one (word copies: 20 words per row) and blank the
 * bottom row. */
static void vga_scroll(void)
{
    const int words_per_row = VGA_COLS / 4;
    int i;

    for (i = 0; i < (VGA_ROWS - 1) * words_per_row; i++)
        VGA_TEXT32[i] = VGA_TEXT32[i + words_per_row];
    for (; i < VGA_ROWS * words_per_row; i++)
        VGA_TEXT32[i] = 0x20202020u;
}

static void vga_newline(void)
{
    vga_col = 0;
    if (++vga_row == VGA_ROWS) {
        vga_scroll();
        vga_row = VGA_ROWS - 1;
    }
}

void vga_putc(char c)
{
    switch (c) {
    case '\n':
        vga_newline();
        break;
    case '\r':
        vga_col = 0;
        break;
    case '\b':                                  /* move left (wraps up) */
        if (vga_col > 0) {
            vga_col--;
        } else if (vga_row > 0) {
            vga_row--;
            vga_col = VGA_COLS - 1;
        }
        break;
    case '\t':
        do {
            vga_putc(' ');
        } while (vga_col & 7);
        return;
    default:
        if (c < ' ' || c > '~')
            return;                             /* ignore other controls */
        VGA_TEXT[vga_row * VGA_COLS + vga_col] = (uint8_t)c;
        if (++vga_col == VGA_COLS)              /* wrap at 80 columns */
            vga_newline();
        break;
    }
    vga_update_cursor();
}

/* ======================================================================== */
/* PS/2 keyboard (scan code set 2)                                           */
/* ======================================================================== */

static const char ps2_map[128] = {
    [0x1C] = 'a', [0x32] = 'b', [0x21] = 'c', [0x23] = 'd', [0x24] = 'e',
    [0x2B] = 'f', [0x34] = 'g', [0x33] = 'h', [0x43] = 'i', [0x3B] = 'j',
    [0x42] = 'k', [0x4B] = 'l', [0x3A] = 'm', [0x31] = 'n', [0x44] = 'o',
    [0x4D] = 'p', [0x15] = 'q', [0x2D] = 'r', [0x1B] = 's', [0x2C] = 't',
    [0x3C] = 'u', [0x2A] = 'v', [0x1D] = 'w', [0x22] = 'x', [0x35] = 'y',
    [0x1A] = 'z',
    [0x45] = '0', [0x16] = '1', [0x1E] = '2', [0x26] = '3', [0x25] = '4',
    [0x2E] = '5', [0x36] = '6', [0x3D] = '7', [0x3E] = '8', [0x46] = '9',
    [0x0E] = '`', [0x4E] = '-', [0x55] = '=', [0x5D] = '\\', [0x54] = '[',
    [0x5B] = ']', [0x4C] = ';', [0x52] = '\'', [0x41] = ',', [0x49] = '.',
    [0x4A] = '/',
    [0x29] = ' ', [0x5A] = '\n', [0x66] = '\b', [0x0D] = '\t', [0x76] = 0x1B,
    /* keypad (treated as Num Lock on) */
    [0x70] = '0', [0x69] = '1', [0x72] = '2', [0x7A] = '3', [0x6B] = '4',
    [0x73] = '5', [0x74] = '6', [0x6C] = '7', [0x75] = '8', [0x7D] = '9',
    [0x71] = '.', [0x7C] = '*', [0x7B] = '-', [0x79] = '+',
};

static const char ps2_map_shift[128] = {
    [0x1C] = 'A', [0x32] = 'B', [0x21] = 'C', [0x23] = 'D', [0x24] = 'E',
    [0x2B] = 'F', [0x34] = 'G', [0x33] = 'H', [0x43] = 'I', [0x3B] = 'J',
    [0x42] = 'K', [0x4B] = 'L', [0x3A] = 'M', [0x31] = 'N', [0x44] = 'O',
    [0x4D] = 'P', [0x15] = 'Q', [0x2D] = 'R', [0x1B] = 'S', [0x2C] = 'T',
    [0x3C] = 'U', [0x2A] = 'V', [0x1D] = 'W', [0x22] = 'X', [0x35] = 'Y',
    [0x1A] = 'Z',
    [0x45] = ')', [0x16] = '!', [0x1E] = '@', [0x26] = '#', [0x25] = '$',
    [0x2E] = '%', [0x36] = '^', [0x3D] = '&', [0x3E] = '*', [0x46] = '(',
    [0x0E] = '~', [0x4E] = '_', [0x55] = '+', [0x5D] = '|', [0x54] = '{',
    [0x5B] = '}', [0x4C] = ':', [0x52] = '"', [0x41] = '<', [0x49] = '>',
    [0x4A] = '?',
    [0x29] = ' ', [0x5A] = '\n', [0x66] = '\b', [0x0D] = '\t', [0x76] = 0x1B,
    [0x70] = '0', [0x69] = '1', [0x72] = '2', [0x7A] = '3', [0x6B] = '4',
    [0x73] = '5', [0x74] = '6', [0x6C] = '7', [0x75] = '8', [0x7D] = '9',
    [0x71] = '.', [0x7C] = '*', [0x7B] = '-', [0x79] = '+',
};

#define SC_BREAK   0xF0     /* next code is a key release */
#define SC_EXT     0xE0     /* next code is an extended key */
#define SC_LSHIFT  0x12
#define SC_RSHIFT  0x59
#define SC_CAPS    0x58

static uint8_t kb_break, kb_ext, kb_lshift, kb_rshift, kb_caps;

/* Feed one scancode byte. Returns an ASCII character, or 0 if this byte does
 * not complete a printable key press (prefix, key release, modifier, ...). */
static char ps2_decode(uint8_t code)
{
    int brk, ext;
    char c;

    if (code == SC_BREAK) { kb_break = 1; return 0; }
    if (code == SC_EXT)   { kb_ext = 1;   return 0; }

    brk = kb_break;
    ext = kb_ext;
    kb_break = 0;
    kb_ext = 0;

    if (!ext && code == SC_LSHIFT) { kb_lshift = !brk; return 0; }
    if (!ext && code == SC_RSHIFT) { kb_rshift = !brk; return 0; }
    if (brk)
        return 0;                               /* ignore key-up codes */
    if (code == SC_CAPS) { kb_caps = !kb_caps; return 0; }

    if (ext) {                                  /* the few extended keys we use */
        if (code == 0x5A) return '\n';          /* keypad Enter */
        if (code == 0x4A) return '/';           /* keypad /     */
        return 0;                               /* arrows, Home, ... ignored */
    }
    if (code >= 128)
        return 0;

    c = (kb_lshift || kb_rshift) ? ps2_map_shift[code] : ps2_map[code];
    if (kb_caps) {                              /* Caps Lock flips letter case */
        if (c >= 'a' && c <= 'z')      c = (char)(c - 'a' + 'A');
        else if (c >= 'A' && c <= 'Z') c = (char)(c - 'A' + 'a');
    }
    return c;
}

static int ps2_try_get_ascii(char *out)
{
    while (PS2_STATUS & PS2_STATUS_RX_VALID) {
        char c = ps2_decode((uint8_t)PS2_RXDATA);   /* read pops the FIFO */
        if (c) {
            *out = c;
            return 1;
        }
    }
    return 0;
}

/* Blocking: wait for the next key press that produces an ASCII character. */
char ps2_get_ascii(void)
{
    char c;
    while (!ps2_try_get_ascii(&c))
        ;
    return c;
}

/* ======================================================================== */
/* Console = VGA (+ UART mirror) out, PS/2 keyboard or UART in               */
/* ======================================================================== */

static void console_putc(char c)
{
    vga_putc(c);
    if (c == '\n')
        uart_putc('\r');
    uart_putc(c);
}

static void console_puts(const char *s)
{
    while (*s)
        console_putc(*s++);
}

static void console_puthex(uint32_t v, int digits)
{
    static const char hex[] = "0123456789ABCDEF";
    for (int shift = (digits - 1) * 4; shift >= 0; shift -= 4)
        console_putc(hex[(v >> shift) & 0xF]);
}

static char console_getchar(void)
{
    char c;
    for (;;) {
        if (ps2_try_get_ascii(&c))
            return c;
        if (uart_try_getc(&c))
            return c;
    }
}

/* ======================================================================== */
/* Small string helpers (no libc)                                            */
/* ======================================================================== */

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

/* ======================================================================== */
/* Line input                                                                */
/* ======================================================================== */

static int read_line(char *buf, int max)
{
    static char last_eol = 0;
    int len = 0;

    for (;;) {
        char c = console_getchar();

        if (c == '\r' || c == '\n') {
            /* second half of a CR LF / LF CR pair from a terminal */
            if (len == 0 && last_eol && c != last_eol) {
                last_eol = 0;
                continue;
            }
            last_eol = c;
            console_putc('\n');
            buf[len] = '\0';
            return len;
        }
        last_eol = 0;

        if (c == '\b' || c == 0x7F) {           /* Backspace / DEL */
            if (len > 0) {
                len--;
                console_puts("\b \b");
            }
        } else if (c >= ' ' && c <= '~') {      /* printable */
            if (len < max - 1) {
                buf[len++] = c;
                console_putc(c);
            }
        }
        /* other control characters (Esc, Tab, ...) are ignored */
    }
}

/* ======================================================================== */
/* Commands                                                                  */
/* ======================================================================== */

static void cmd_help(const char *arg);
static void cmd_sw(const char *arg);
static void cmd_led(const char *arg);
static void cmd_clear(const char *arg);

struct command {
    const char *name;
    const char *usage;
    void (*fn)(const char *arg);
};

static const struct command commands[] = {
    { "help",  "help        list commands",            cmd_help  },
    { "sw",    "sw          show switch state (hex)",  cmd_sw    },
    { "led",   "led <hex>   set LEDs, e.g. led A5A5",  cmd_led   },
    { "clear", "clear       clear the screen",         cmd_clear },
};
#define N_COMMANDS (sizeof(commands) / sizeof(commands[0]))

static void cmd_help(const char *arg)
{
    (void)arg;
    console_puts("Commands:\n");
    for (unsigned i = 0; i < N_COMMANDS; i++) {
        console_puts("  ");
        console_puts(commands[i].usage);
        console_puts("\n");
    }
}

static void cmd_sw(const char *arg)
{
    (void)arg;
    console_puts("SW = 0x");
    console_puthex(GPIO_SW & 0xFFFF, 4);
    console_puts("\n");
}

static void cmd_led(const char *arg)
{
    uint32_t v;

    if (*arg == '\0') {
        console_puts("usage: led <hex>   (0 - FFFF)\n");
        return;
    }
    if (parse_hex(arg, &v) != 0 || v > 0xFFFF) {
        console_puts("error: expected a hex value 0 - FFFF\n");
        return;
    }
    GPIO_LED = v;
    console_puts("LED = 0x");
    console_puthex(v, 4);
    console_puts("\n");
}

static void cmd_clear(const char *arg)
{
    (void)arg;
    vga_clear();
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
    console_puts("unknown command: ");
    console_puts(cmd);
    console_puts("  (type 'help')\n");
}

/* ======================================================================== */
/* main                                                                      */
/* ======================================================================== */

int main(void)
{
    char line[LINE_MAX];

    VGA_FG_COLOR = VGA_RGB(0xF, 0xF, 0xF);
    VGA_BG_COLOR = VGA_RGB(0x0, 0x0, 0x0);
    VGA_CTRL = VGA_CTRL_CURSOR_EN | VGA_CTRL_CURSOR_BLINK;
    vga_clear();

    console_puts("WHEEL OS Booting...\n");
    console_puts("Type 'help' for a list of commands.\n");

    for (;;) {
        console_puts("wheel> ");
        read_line(line, LINE_MAX);
        execute(line);
    }

    return 0;
}

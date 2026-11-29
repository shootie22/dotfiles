/*
 * interception-tools filter against switch chatter: a key pressed again
 * within WINDOW ms of its release is a bounce, so that press is dropped
 * along with its repeats and release. Everything else passes through as it
 * comes, without delay.
 *
 * usage: intercept -g $DEVNODE | debounce [WINDOW] | uinput -d $DEVNODE
 */
#include <linux/input.h>
#include <stdio.h>
#include <stdlib.h>

static long long ms(const struct input_event *e) {
    return e->input_event_sec * 1000LL + e->input_event_usec / 1000;
}

int main(int argc, char *argv[]) {
    long long window = argc > 1 ? atoll(argv[1]) : 35;
    static long long released[KEY_CNT];
    static unsigned char dropping[KEY_CNT];
    struct input_event e;

    setbuf(stdin, NULL);
    setbuf(stdout, NULL);

    while (fread(&e, sizeof e, 1, stdin) == 1) {
        if (e.type == EV_KEY && e.code < KEY_CNT) {
            if (e.value == 1 && released[e.code] &&
                ms(&e) - released[e.code] < window)
                dropping[e.code] = 1;
            /* A dropped release counts too, so a burst of bounces stays
             * one keystroke. */
            if (e.value == 0)
                released[e.code] = ms(&e);
            if (dropping[e.code]) {
                if (e.value == 0)
                    dropping[e.code] = 0;
                continue;
            }
        }
        if (fwrite(&e, sizeof e, 1, stdout) != 1)
            return EXIT_FAILURE;
    }
    return EXIT_SUCCESS;
}

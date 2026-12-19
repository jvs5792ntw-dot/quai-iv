"""Run BCD's pacing checks with a deterministic clock on shared macOS runners.

The original pacing function, assertions and patch checks remain intact. Only
clock and sleep calls in the host test executable use the virtual clock.
"""
from pathlib import Path
import sys

root = Path.cwd()
test = root / 'tests/host/check-vk-fps-cap.py'
source = test.read_text()
anchor = '    (tmp / "pace.c").write_text('
assert source.count(anchor) == 1, 'Upstream timing harness changed'
clock = r'''
#include <mach/mach_time.h>
static uint64_t quai_ticks = 1000000000ULL;
static uint64_t quai_absolute_time(void) { return quai_ticks; }
static kern_return_t quai_wait_until(uint64_t deadline) {
    if (deadline > quai_ticks) quai_ticks = deadline;
    return KERN_SUCCESS;
}
static int quai_usleep(useconds_t microseconds) {
    mach_timebase_info_data_t scale;
    mach_timebase_info(&scale);
    quai_ticks += (uint64_t)microseconds * 1000 * scale.denom / scale.numer;
    return 0;
}
static int quai_clock_gettime(clockid_t clock, struct timespec *time) {
    (void)clock;
    mach_timebase_info_data_t scale;
    mach_timebase_info(&scale);
    uint64_t nanoseconds = quai_ticks * scale.numer / scale.denom;
    time->tv_sec = nanoseconds / 1000000000ULL;
    time->tv_nsec = nanoseconds % 1000000000ULL;
    return 0;
}
#define mach_absolute_time quai_absolute_time
#define mach_wait_until quai_wait_until
#define usleep quai_usleep
#define clock_gettime quai_clock_gettime
'''
source = source.replace(anchor, '    body = ' + repr(clock) + ' + body\n' + anchor, 1)
print('Using a virtual clock for the host pacing harness; runtime source and assertions are unchanged.', flush=True)
exec(compile(source, str(test), 'exec'), {'__name__': '__main__', '__file__': str(test)})

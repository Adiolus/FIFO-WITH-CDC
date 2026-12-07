# Baseline audit at fd3e015

The default FIFO stores 16 eight-bit words. Binary pointers address memory.
Each registered Gray pointer crosses through two destination-clock stages.
The registered write-domain full flag compares the next write Gray pointer
to the synchronised read pointer with its two most significant bits inverted.
The registered read-domain empty flag compares the next read Gray pointer to
the synchronised write pointer for equality.

The bench uses fixed 10 ns write and 14 ns read periods, a byte queue, blocked
pointer assertions, fill/drain, wrap attempts, and 300 writer / 260 reader
random stimulus edges. It filters handshakes with a private reset signal.
It also issues one read attempt per write in the wrap test despite the
empty flag's synchronisation delay. A blocked read can leave a word queued
while the test waits for empty with the reader idle.

At external reset release, full is low while the write reset pipeline still
holds the pointer at zero. Two consecutive advertised writes can disappear.
The existing scoreboard masks this interval. There is only one reset pin,
and the repository contains no SDC for Gray-bus implementation.

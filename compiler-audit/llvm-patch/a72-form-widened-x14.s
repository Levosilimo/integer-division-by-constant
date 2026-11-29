# The widened form LLVM emits for `x / 14u` without the 0001 patch: a 33-bit magic
# 0x2492492493 in the high half of a 64-bit multiply. Verbatim `llc -O2` output;
# the i32 -> i64 zero extension is folded into the multiply and costs nothing,
# which is what isZExtFree() calls free without pricing the multiply that follows.
# Owner of every "widened" number quoted from llvm-mca in this directory.
	.text
	mov	w8, w0
	mov	x9, #1342177280       // =0x50000000
	movk	x9, #9362, lsl #32
	movk	x9, #4681, lsl #48
	umulh	x0, x8, x9

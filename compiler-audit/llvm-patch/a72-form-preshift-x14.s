# The pre-shifted form LLVM emits for `x / 14u` once the 0001 patch is applied.
# Divided-by-14 magic 0x92492493, halved then multiplied in 32 bits, shifted out.
# Owner of every "pre-shifted" number quoted from llvm-mca in this directory.
	.text
	lsr	w8, w0, #1
	mov	w9, #9363             // 0x2493
	movk	w9, #37449, lsl #16   // -> 0x92492493
	umull	x8, w8, w9
	lsr	x0, x8, #34

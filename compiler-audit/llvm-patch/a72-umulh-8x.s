	.text
	movz x1, #0x24a0
	movk x1, #0x9249, lsl #16
	movk x1, #0x2492, lsl #32
	uxtw x0, w0
	umulh x0, x0, x1
	umulh x0, x0, x1
	umulh x0, x0, x1
	umulh x0, x0, x1
	umulh x0, x0, x1
	umulh x0, x0, x1
	umulh x0, x0, x1
	umulh x0, x0, x1

# The dependent-chain shape the bench times for the pre-shifted form, with the
# 32-bit magic in w9 hoisted out of the loop the way the bench hoists it.
# Owner of the `form_latency` comparison quoted from llvm-mca in this directory.
	.text
	lsr	w8, w0, #1
	umull	x8, w8, w9
	lsr	x8, x8, #34

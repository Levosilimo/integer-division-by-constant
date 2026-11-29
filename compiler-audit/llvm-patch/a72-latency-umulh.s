# The dependent-chain shape the bench times for the widened form: one multiply,
# loop-carried through the destination register. Owner of the `form_latency`
# comparison quoted from llvm-mca in this directory.
	.text
	umulh	x8, x8, x9

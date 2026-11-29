  4008b0:	add	x28, x28, #0x998
  4008b4:	stp	w23, w24, [sp, #4]
  4008b8:	stp	w2, w8, [sp, #12]
  4008bc:	ldp	w30, w18, [x28, #-16]
  4008c0:	ldp	w24, w17, [x28, #-8]
  4008c4:	mov	w2, w22
  4008c8:	mov	w22, w5
  4008cc:	mov	w5, w26
  4008d0:	mov	x0, #0x50000000            	// #1342177280
  4008d4:	movk	x0, #0x2492, lsl #32
  4008d8:	movk	x0, #0x1249, lsl #48
  4008dc:	umulh	x26, x30, x0
  4008e0:	ldp	w25, w23, [x28]
  4008e4:	umulh	x8, x18, x0
  4008e8:	add	w9, w24, w24, lsl #2
  4008ec:	ldr	w10, [sp, #24]
  4008f0:	add	w9, w9, w10
  4008f4:	add	w10, w30, w30, lsl #1
  4008f8:	eor	w10, w10, w18, lsr #5
  4008fc:	add	w4, w4, w10
  400900:	umulh	x10, x24, x0
  400904:	add	w11, w26, w11
  400908:	umulh	x26, x17, x0
  40090c:	add	w12, w8, w12
  400910:	add	w13, w10, w13
  400914:	umulh	x8, x25, x0
  400918:	add	w14, w26, w14
  40091c:	add	w15, w8, w15
  400920:	umulh	x8, x23, x0
  400924:	add	w1, w8, w1
  400928:	ldp	w8, w10, [x28, #8]
  40092c:	umulh	x26, x8, x0
  400930:	add	w3, w26, w3
  400934:	umulh	x26, x10, x0
  400938:	add	w16, w26, w16
  40093c:	lsr	w26, w25, #3
  400940:	orr	w26, w26, w17, lsl #7
  400944:	add	w9, w26, w9
  400948:	str	w9, [sp, #24]
  40094c:	mov	w9, #0x5a5a                	// #23130
  400950:	movk	w9, #0x5a5a, lsl #16
  400954:	eor	w9, w30, w9
  400958:	add	w6, w6, w9
  40095c:	mov	w9, #0xa5a5                	// #42405
  400960:	movk	w9, #0xa5a5, lsl #16
  400964:	eor	w9, w18, w9
  400968:	add	w7, w7, w9
  40096c:	extr	w9, w24, w17, #30
  400970:	add	w19, w19, w9
  400974:	extr	w9, w25, w23, #28
  400978:	add	w20, w20, w9
  40097c:	add	w9, w8, w8, lsl #3
  400980:	add	w21, w21, w9
  400984:	lsr	w9, w23, #3
  400988:	ldr	w0, [sp, #28]
  40098c:	sub	w26, w0, w9
  400990:	add	w9, w26, w9, lsl #3
  400994:	str	w9, [sp, #28]
  400998:	mov	w26, w5
  40099c:	mov	w5, w22
  4009a0:	mov	w22, w2
  4009a4:	ldr	w2, [sp, #12]
  4009a8:	lsr	w9, w8, #9
  4009ac:	mov	w0, #0xb                   	// #11
  4009b0:	madd	w26, w9, w0, w26
  4009b4:	mov	w0, #0xff00ff              	// #16711935
  4009b8:	and	w9, w30, w0
  4009bc:	add	w22, w22, w9
  4009c0:	and	w9, w18, w0
  4009c4:	add	w2, w2, w9
  4009c8:	lsr	w9, w24, #16
  4009cc:	ldr	w24, [sp, #8]
  4009d0:	add	w9, w9, w17, uxth
  4009d4:	add	w24, w9, w24
  4009d8:	lsr	w9, w25, #16
  4009dc:	add	w9, w9, w23, uxth
  4009e0:	ldr	w23, [sp, #4]
  4009e4:	add	w23, w9, w23
  4009e8:	mov	w9, #0xd                   	// #13
  4009ec:	madd	w5, w10, w9, w5
  4009f0:	eor	w9, w10, w30
  4009f4:	ldr	w17, [sp, #20]
  4009f8:	sub	w10, w17, w10, lsr #1
  4009fc:	eor	w17, w8, w18
  400a00:	add	w9, w9, w17
  400a04:	add	w8, w10, w8, lsl #1
  400a08:	str	w8, [sp, #20]
  400a0c:	ldr	w8, [sp, #16]
  400a10:	add	w8, w9, w8
  400a14:	add	x27, x27, #0x8
  400a18:	add	x28, x28, #0x20
  400a1c:	cmp	x27, #0xff8
  400a20:	b.cc	4008b4 <main+0x104>  // b.lo, b.ul, b.last

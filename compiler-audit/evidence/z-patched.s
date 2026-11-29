  4008b0:	str	w8, [sp, #4]
  4008b4:	mov	x21, #0xfffffffffffffff8    	// #-8
  4008b8:	adrp	x23, 491000 <_dl_main_map+0x30>
  4008bc:	add	x23, x23, #0x998
  4008c0:	str	x5, [sp, #8]
  4008c4:	stp	w4, w11, [sp, #40]
  4008c8:	str	w12, [sp, #48]
  4008cc:	ldp	w25, w26, [x23, #-16]
  4008d0:	lsr	w8, w25, #1
  4008d4:	umull	x8, w8, w24
  4008d8:	lsr	w9, w26, #1
  4008dc:	umull	x16, w9, w24
  4008e0:	mov	w4, w3
  4008e4:	mov	w3, w14
  4008e8:	mov	w14, w13
  4008ec:	mov	x13, x6
  4008f0:	ldp	w5, w6, [x23, #-8]
  4008f4:	lsr	w9, w5, #1
  4008f8:	mov	w12, w20
  4008fc:	umull	x20, w9, w24
  400900:	mov	w11, #0x2493                	// #9363
  400904:	movk	w11, #0x9249, lsl #16
  400908:	mov	w24, w7
  40090c:	ldp	w7, w9, [x23]
  400910:	add	x8, x19, x8, lsr #34
  400914:	str	x8, [sp, #32]
  400918:	add	x8, x22, x16, lsr #34
  40091c:	str	x8, [sp, #24]
  400920:	ldp	w19, w8, [x23, #8]
  400924:	add	x16, x27, x20, lsr #34
  400928:	str	x16, [sp, #16]
  40092c:	lsr	w20, w6, #1
  400930:	umull	x20, w20, w11
  400934:	ldr	x16, [sp, #56]
  400938:	add	x16, x16, x20, lsr #34
  40093c:	str	x16, [sp, #56]
  400940:	lsr	w20, w7, #1
  400944:	umull	x20, w20, w11
  400948:	add	x30, x30, x20, lsr #34
  40094c:	lsr	w20, w9, #1
  400950:	umull	x20, w20, w11
  400954:	add	x28, x28, x20, lsr #34
  400958:	add	w20, w25, w25, lsl #1
  40095c:	eor	w20, w20, w26, lsr #5
  400960:	add	w16, w10, w20
  400964:	add	w20, w5, w5, lsl #2
  400968:	add	w20, w20, w15
  40096c:	lsr	w10, w7, #3
  400970:	orr	w10, w10, w6, lsl #7
  400974:	add	w15, w10, w20
  400978:	mov	w10, #0x5a5a                	// #23130
  40097c:	movk	w10, #0x5a5a, lsl #16
  400980:	eor	w10, w25, w10
  400984:	add	w17, w17, w10
  400988:	mov	w10, #0xa5a5                	// #42405
  40098c:	movk	w10, #0xa5a5, lsl #16
  400990:	eor	w10, w26, w10
  400994:	add	w18, w18, w10
  400998:	extr	w10, w5, w6, #30
  40099c:	add	w0, w0, w10
  4009a0:	extr	w10, w7, w9, #28
  4009a4:	add	w1, w1, w10
  4009a8:	add	w10, w19, w19, lsl #3
  4009ac:	add	w2, w2, w10
  4009b0:	lsr	w10, w19, #1
  4009b4:	umull	x10, w10, w11
  4009b8:	add	x10, x13, x10, lsr #34
  4009bc:	mov	w13, w14
  4009c0:	mov	w14, w3
  4009c4:	mov	w3, w4
  4009c8:	ldp	w4, w11, [sp, #40]
  4009cc:	mov	w27, #0xb                   	// #11
  4009d0:	mov	w22, #0xff00ff              	// #16711935
  4009d4:	and	w20, w25, w22
  4009d8:	add	w3, w3, w20
  4009dc:	and	w20, w26, w22
  4009e0:	add	w4, w4, w20
  4009e4:	lsr	w5, w5, #16
  4009e8:	add	w5, w5, w6, uxth
  4009ec:	add	w11, w5, w11
  4009f0:	lsr	w5, w7, #16
  4009f4:	add	w5, w5, w9, uxth
  4009f8:	add	w20, w5, w12
  4009fc:	lsr	w5, w8, #1
  400a00:	sub	w6, w24, w5
  400a04:	mov	w24, #0x2493                	// #9363
  400a08:	movk	w24, #0x9249, lsl #16
  400a0c:	umull	x5, w5, w24
  400a10:	ldr	x12, [sp, #8]
  400a14:	add	x5, x12, x5, lsr #34
  400a18:	ldp	w12, w7, [sp, #48]
  400a1c:	lsr	w9, w9, #3
  400a20:	sub	w7, w7, w9
  400a24:	add	w9, w7, w9, lsl #3
  400a28:	str	w9, [sp, #52]
  400a2c:	lsr	w9, w19, #9
  400a30:	madd	w12, w9, w27, w12
  400a34:	eor	w9, w8, w25
  400a38:	eor	w7, w19, w26
  400a3c:	add	w9, w9, w7
  400a40:	add	w13, w9, w13
  400a44:	mov	w9, #0xd                   	// #13
  400a48:	madd	w14, w8, w9, w14
  400a4c:	add	w7, w6, w19, lsl #1
  400a50:	ldp	x22, x19, [sp, #24]
  400a54:	ldr	x27, [sp, #16]
  400a58:	ldr	x8, [sp, #56]
  400a5c:	str	x8, [sp, #56]
  400a60:	mov	w6, w10
  400a64:	mov	w10, w16
  400a68:	add	x21, x21, #0x8
  400a6c:	add	x23, x23, #0x20
  400a70:	cmp	x21, #0xff8
  400a74:	b.cc	4008c0 <main+0x110>  // b.lo, b.ul, b.last

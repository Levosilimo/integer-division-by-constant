l_gcc:
.LFB27:
	.cfi_startproc
	endbr64
	testl	%esi, %esi
	jle	.L2
	xorl	%edx, %edx
	.p2align 4
	.p2align 3
.L3:
	movl	%edi, %eax
	incl	%edx
	imulq	$613566757, %rax, %rax
	shrq	$32, %rax
	subl	%eax, %edi
	shrl	%edi
	addl	%eax, %edi
	shrl	$2, %edi
	cmpl	%edx, %esi
	jne	.L3
.L2:
	movl	%edi, sink(%rip)
	ret
	.cfi_endproc
.LFE27:
	.size	l_gcc, .-l_gcc
l_mit:
.LFB28:
	.cfi_startproc
	endbr64
	movl	%edi, %eax
	testl	%esi, %esi
	jle	.L7
	xorl	%ecx, %ecx
	movabsq	$2635249153617166336, %rdi
	.p2align 4
	.p2align 3
.L8:
	movl	%eax, %eax
	incl	%ecx
	mulq	%rdi
	movq	%rdx, %rax
	cmpl	%ecx, %esi
	jne	.L8
.L7:
	movl	%eax, sink(%rip)
	ret
	.cfi_endproc
.LFE28:
	.size	l_mit, .-l_mit
t_gcc:
.LFB30:
	.cfi_startproc
	endbr64
	pushq	%rbp
	.cfi_def_cfa_offset 16
	.cfi_offset 6, -16
	movl	%esi, %ebp
	movl	%edi, %eax
	leal	1(%rdi), %r10d
	leal	2(%rdi), %esi
	leal	3(%rdi), %r9d
	leal	4(%rdi), %edx
	leal	5(%rdi), %r8d
	leal	6(%rdi), %ecx
	pushq	%rbx
	.cfi_def_cfa_offset 24
	.cfi_offset 3, -24
	addl	$7, %edi
	testl	%ebp, %ebp
	jle	.L13
	xorl	%ebx, %ebx
	.p2align 4
	.p2align 3
.L14:
	movl	%eax, %r11d
	imulq	$613566757, %r11, %r11
	shrq	$32, %r11
	subl	%r11d, %eax
	shrl	%eax
	addl	%r11d, %eax
	movl	%r10d, %r11d
	imulq	$613566757, %r11, %r11
	shrl	$2, %eax
	shrq	$32, %r11
	subl	%r11d, %r10d
	shrl	%r10d
	addl	%r11d, %r10d
	movl	%esi, %r11d
	imulq	$613566757, %r11, %r11
	shrl	$2, %r10d
	shrq	$32, %r11
	subl	%r11d, %esi
	shrl	%esi
	addl	%r11d, %esi
	movl	%r9d, %r11d
	imulq	$613566757, %r11, %r11
	shrl	$2, %esi
	shrq	$32, %r11
	subl	%r11d, %r9d
	shrl	%r9d
	addl	%r11d, %r9d
	movl	%edx, %r11d
	imulq	$613566757, %r11, %r11
	shrl	$2, %r9d
	shrq	$32, %r11
	subl	%r11d, %edx
	shrl	%edx
	addl	%r11d, %edx
	movl	%r8d, %r11d
	imulq	$613566757, %r11, %r11
	shrl	$2, %edx
	shrq	$32, %r11
	subl	%r11d, %r8d
	incl	%ebx
	shrl	%r8d
	addl	%r11d, %r8d
	movl	%ecx, %r11d
	imulq	$613566757, %r11, %r11
	shrl	$2, %r8d
	shrq	$32, %r11
	subl	%r11d, %ecx
	shrl	%ecx
	addl	%r11d, %ecx
	movl	%edi, %r11d
	imulq	$613566757, %r11, %r11
	shrl	$2, %ecx
	shrq	$32, %r11
	subl	%r11d, %edi
	shrl	%edi
	addl	%r11d, %edi
	shrl	$2, %edi
	cmpl	%ebx, %ebp
	jne	.L14
.L13:
	xorl	%r10d, %eax
	xorl	%r9d, %esi
	xorl	%r8d, %edx
	xorl	%edi, %ecx
	xorl	%esi, %eax
	xorl	%ecx, %edx
	popq	%rbx
	.cfi_def_cfa_offset 16
	popq	%rbp
	.cfi_def_cfa_offset 8
	xorl	%edx, %eax
	movl	%eax, sink(%rip)
	ret
	.cfi_endproc
.LFE30:
	.size	t_gcc, .-t_gcc
t_mit:
.LFB31:
	.cfi_startproc
	endbr64
	pushq	%r15
	.cfi_def_cfa_offset 16
	.cfi_offset 15, -16
	movl	%edi, %eax
	pushq	%r14
	.cfi_def_cfa_offset 24
	.cfi_offset 14, -24
	pushq	%r13
	.cfi_def_cfa_offset 32
	.cfi_offset 13, -32
	pushq	%r12
	.cfi_def_cfa_offset 40
	.cfi_offset 12, -40
	pushq	%rbp
	.cfi_def_cfa_offset 48
	.cfi_offset 6, -48
	pushq	%rbx
	.cfi_def_cfa_offset 56
	.cfi_offset 3, -56
	movl	%esi, %ebx
	movl	%esi, -12(%rsp)
	leal	1(%rdi), %ecx
	leal	3(%rax), %r8d
	addl	$2, %edi
	leal	4(%rax), %esi
	leal	5(%rax), %ebp
	leal	6(%rax), %r14d
	leal	7(%rax), %r15d
	testl	%ebx, %ebx
	jle	.L18
	xorl	%r11d, %r11d
	movabsq	$2635249153617166336, %r10
	.p2align 4
	.p2align 3
.L19:
	movl	%eax, %r12d
	movl	%ecx, %ecx
	movl	%r8d, %r8d
	movl	%esi, %esi
	movq	%r12, %rdx
	incl	%r11d
	cmpl	%r11d, -12(%rsp)
	mulx	%r10, %r12, %r13
	movl	%edi, %r12d
	movq	%rcx, %rdx
	mulx	%r10, %rcx, %rbx
	movq	%r12, %rdx
	movq	%r13, %rax
	mulx	%r10, %r12, %r13
	movq	%r8, %rdx
	movl	%ebp, %r12d
	movq	%rbx, %rcx
	mulx	%r10, %r8, %r9
	movq	%rsi, %rdx
	movl	%r13d, %ebx
	mulx	%r10, %rsi, %rdi
	movq	%r12, %rdx
	movq	%r9, %r8
	mulx	%r10, %r12, %r13
	movl	%r14d, %r12d
	movq	%rdi, %rsi
	movl	%ebx, %edi
	movq	%r12, %rdx
	movl	%r13d, %ebp
	mulx	%r10, %r12, %r13
	movl	%r15d, %r12d
	movq	%r12, %rdx
	movl	%r13d, %r14d
	mulx	%r10, %r12, %r13
	movl	%r13d, %r15d
	jne	.L19
.L18:
	xorl	%r15d, %r14d
	xorl	%ebp, %esi
	xorl	%ecx, %eax
	xorl	%r8d, %edi
	xorl	%r14d, %esi
	xorl	%edi, %eax
	popq	%rbx
	.cfi_def_cfa_offset 48
	popq	%rbp
	.cfi_def_cfa_offset 40
	xorl	%esi, %eax
	popq	%r12
	.cfi_def_cfa_offset 32
	popq	%r13
	.cfi_def_cfa_offset 24
	movl	%eax, sink(%rip)
	popq	%r14
	.cfi_def_cfa_offset 16
	popq	%r15
	.cfi_def_cfa_offset 8
	ret
	.cfi_endproc
.LFE31:
	.size	t_mit, .-t_mit

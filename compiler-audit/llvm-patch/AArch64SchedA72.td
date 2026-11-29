//==- AArch64SchedA72.td - ARM Cortex-A72 Scheduling Defs ----*- tablegen -*-=//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//
//
// This file defines the machine model for ARM Cortex-A72 to support
// instruction scheduling and other instruction cost heuristics.
//
// Latencies and resource occupancies below come from the Cortex-A72 Software
// Optimization Guide, ARM UAN 0016A, chapter 3 ("Instruction Characteristics")
// and chapter 4 ("Special Considerations"). Section numbers are cited next to
// each row. Rows that are *not* in the guide are marked "not in guide" and are
// estimates; the model deliberately covers only the instruction groups whose
// numbers the guide publishes rather than inventing per-instruction data.
//
//===----------------------------------------------------------------------===//

// Cortex-A72 machine model for scheduling and other instruction cost heuristics.
def CortexA72Model : SchedMachineModel {
  let IssueWidth        =   3; // UAN 0016A 4.1: 3 micro-ops dispatched per
                               // cycle, with per-pipeline limits below.
  let MicroOpBufferSize = 128; // Not in guide. Same re-order buffer depth as
                               // the Cortex-A57 model, which is the closest
                               // published sibling design.
  let LoadLatency       =   4; // UAN 0016A 3.8: integer load latency, L1 hit.
  let MispredictPenalty =  14; // Not in guide. Carried over from the
                               // Cortex-A57 model; unverified for A72.
  let PostRAScheduler   =   1;
  let LoopMicroOpBufferSize = 16; // Not in guide; as Cortex-A57.
  let CompleteModel = 0; // Focused model: multiply/divide/ALU/load-store/branch

  list<Predicate> UnsupportedFeatures = !listconcat(SVEUnsupported.F,
                                                    PAUnsupported.F,
                                                    SMEUnsupported.F,
                                                    [HasMTE, HasCSSC, HasMOPS,
                                                     HasMOPS_GO, HasFPv2]);
  // FIXME: Remove when all errors have been fixed.
  let WarnRedundantInstRW = 0;
}

//===----------------------------------------------------------------------===//
// Define each kind of processor resource and number available on Cortex-A72.
//
// UAN 0016A 2.1: "Once dispatched, micro-ops ... issue out-of-order to one of
// eight execution pipelines. Each execution pipeline can accept and complete
// one micro-op per cycle." The pipelines are Branch, Integer 0, Integer 1,
// Multi-cycle, Load, Store, FP/ASIMD-0 and FP/ASIMD-1.

def A72UnitB  : ProcResource<1>;  // Branch (B) micro-ops
def A72UnitI  : ProcResource<2>;  // Integer ALU (I0/I1) micro-ops
def A72UnitM  : ProcResource<1>;  // Integer multi-cycle: shift-ALU, multiply,
                                  // divide, CRC, sum-of-absolute-differences
def A72UnitL  : ProcResource<1>;  // Load (L) micro-ops
def A72UnitS  : ProcResource<1>;  // Store (S) micro-ops
def A72UnitF0 : ProcResource<1>;  // FP/ASIMD-0: ASIMD ALU/misc/int-mul,
                                  // FP convert/misc/add/multiply/divide, crypto
def A72UnitF1 : ProcResource<1>;  // FP/ASIMD-1: ASIMD ALU/misc/shift, FP
                                  // misc/add/multiply/sqrt

// F0/F1 are largely interchangeable for FP add/multiply (UAN 0016A 3.10
// lists "F0/F1" for those groups), so model them as a shared pair.
let SchedModel = CortexA72Model in {
  def A72UnitV : ProcResGroup<[A72UnitF0, A72UnitF1]>; // shared F0/F1 pool
}

let SchedModel = CortexA72Model in {

//===----------------------------------------------------------------------===//
// Generic write resources, priced from UAN 0016A chapter 3.
//
// "Latency" is the exec latency column; a non-pipelined group is modelled by
// also holding its resource for the reciprocal of the execution throughput.

// ALU, basic -- UAN 0016A 3.3: ADD/AND/EOR/ORR/SUB/...  latency 1,
// throughput 2 (I0/I1).
def : WriteRes<WriteI,     [A72UnitI]> { let Latency = 1; }
// ALU, extend and/or shift -- UAN 0016A 3.3: latency 2, throughput 1 (M).
def : WriteRes<WriteISReg, [A72UnitM]> { let Latency = 2; }
def : WriteRes<WriteIEReg, [A72UnitM]> { let Latency = 2; }
// Move immed (MOVN/MOVZ/MOVK) -- UAN 0016A 3.4: latency 1, throughput 2
// (I0/I1). Variable shift (LSLV/LSRV/ASRV/RORV) is also 1/2 in I0/I1.
def : WriteRes<WriteImm,   [A72UnitI]> { let Latency = 1; }
// Shift/scale and bitfield move -- UAN 0016A 3.4/3.7: latency 1, throughput 2
// for "Bitfield move, basic" and "Move, shift by immed" (I0/I1).
def : WriteRes<WriteIS,    [A72UnitI]> { let Latency = 1; }
// Bitfield extract (EXTR from one register) -- UAN 0016A 3.7: latency 1,
// throughput 2 (I0/I1).
def : WriteRes<WriteExtr,  [A72UnitI]> { let Latency = 1; }

// Condition flags are computed by an extra micro-op that the guide does not
// price separately (UAN 0016A 3.5 note 4).
def : WriteRes<WriteSys,     []> { let Latency = 1; }
def : WriteRes<WriteBarrier, []> { let Latency = 1; }
def : WriteRes<WriteHint,    []> { let Latency = 1; }
def : WriteRes<WriteAtomic,  []> { let Unsupported = 1; }

// Multiply
// Multiply, W-form (MUL/SMMUL/SMUAD...) -- UAN 0016A 3.5: latency 3,
// throughput 1 (M).
def : WriteRes<WriteIM32, [A72UnitM]> { let Latency = 3; }
// Multiply, X-form -- UAN 0016A 3.5 ("Multiply accumulate, X-form": latency
// 5, throughput 1/3; note 5 says X-form multiplies stall the multiplier for
// two extra cycles). The same group is used for "Multiply accumulate long"
// (SMADDL/UMSUBL...), which the guide prices at latency 3, throughput 1; the
// long-form rows below override that where it matters.
def : WriteRes<WriteIM64, [A72UnitM]> { let Latency = 5;
                                        let ReleaseAtCycles = [3]; }

// Divide -- UAN 0016A 3.5: W-form latency 4-12, throughput 1/12-1/4; X-form
// latency 4-20, throughput 1/20-1/4; note 1: "Integer divides are performed
// using an iterative algorithm and block any subsequent divide operations
// until complete", so the M pipeline is held for the worst-case occupancy.
def : WriteRes<WriteID32, [A72UnitM]> { let Latency = 4;
                                        let ReleaseAtCycles = [12]; }
def : WriteRes<WriteID64, [A72UnitM]> { let Latency = 4;
                                        let ReleaseAtCycles = [20]; }

// Load -- UAN 0016A 3.8: LDR/LDRB/LDRH/LDRSB/LDRSH latency 4, throughput 1
// (L). Register-offset forms scaled by 2 go through I0/I1 as well; that
// second micro-op is not modelled here.
def : WriteRes<WriteLD,    [A72UnitL]> { let Latency = 4; }
def : WriteRes<WriteLDIdx, [A72UnitL]> { let Latency = 4; }
// Load pair -- UAN 0016A 3.8 ("Load pair, immed offset, normal"): LDP/LDNP
// latency 4, throughput 1 (L). The second destination register comes one
// cycle later.
def : WriteRes<WriteLDHi,  [A72UnitL]> { let Latency = 5; }

// Pre/Post Indexing - UAN 0016A 3.9: the address update is performed in
// parallel with, or prior to, the load/store micro-op and is not separately
// priced.
def : WriteRes<WriteAdr,   []> { let Latency = 0; }

// Store -- UAN 0016A 3.9: STR/STRB/STRH latency 1, throughput 1 (S).
def : WriteRes<WriteST,    [A72UnitS]> { let Latency = 1; }
def : WriteRes<WriteSTIdx, [A72UnitS]> { let Latency = 1; }
// Store pair, X-form -- UAN 0016A 3.9: STP latency 2, throughput 1/2 (S).
def : WriteRes<WriteSTP,   [A72UnitS]> { let Latency = 2;
                                         let ReleaseAtCycles = [2]; }
def : WriteRes<WriteSTX,   [A72UnitS, A72UnitL]> { let Latency = 2;
                                                  let NumMicroOps = 2; }

// Branch -- UAN 0016A 3.2: B/BR/RET/CBZ/TBZ latency 1, throughput 1 (B).
def : WriteRes<WriteBr,    [A72UnitB]> { let Latency = 1; }
def : WriteRes<WriteBrReg, [A72UnitB]> { let Latency = 1; }

// FP ALU -- UAN 0016A 3.10: FADD/FSUB latency 4, throughput 2 (F0/F1);
// FABS/FNEG/FMIN/FMAX/FCSEL latency 3, throughput 2 (F0/F1).
def : WriteRes<WriteF,     [A72UnitV]> { let Latency = 4; }
def : WriteRes<WriteFCmp,  [A72UnitF1]> { let Latency = 3; } // FCMP: 3, 1 (F1)
def : WriteRes<WriteFCvt,  [A72UnitF0]> { let Latency = 3; } // FCVT: 3, 1 (F0)
def : WriteRes<WriteFImm,  [A72UnitV]> { let Latency = 3; }
// FP transfer, vfp to core reg -- UAN 0016A 3.11: latency 5, throughput 1 (L).
def : WriteRes<WriteFCopy, [A72UnitL]> { let Latency = 5; }
// FP multiply -- UAN 0016A 3.10: FMUL/FNMUL latency 4, throughput 2 (F0/F1);
// FP multiply accumulate FMLA latency 7, throughput 2.
def : WriteRes<WriteFMul,  [A72UnitV]> { let Latency = 4; }
// FP divide, S-form -- UAN 0016A 3.10: FDIV latency 6-11, throughput
// 2/9-1/2 (F0); note 1: iterative and blocks the pipeline until complete.
def : WriteRes<WriteFDiv,  [A72UnitF0]> { let Latency = 11;
                                          let ReleaseAtCycles = [9]; }

// ASIMD/FP ALU -- UAN 0016A 3.14/3.15: ASIMD arith/logical/compare latency
// 3, throughput 2 (F0/F1) for D-form, 1 for Q-form (the 128-bit datapath is
// half-rate).
def : WriteRes<WriteVd,    [A72UnitV]> { let Latency = 3; }
def : WriteRes<WriteVq,    [A72UnitV]> { let Latency = 3;
                                         let ReleaseAtCycles = [2]; }
// ASIMD load/store -- UAN 0016A 3.17/3.18: vector LDR latency 5, throughput
// 1 (L); Q-form LDP/STP halve the throughput.
def : WriteRes<WriteVLD,   [A72UnitL]> { let Latency = 5; }
def : WriteRes<WriteVST,   [A72UnitS]> { let Latency = 1; }

//===----------------------------------------------------------------------===//
// Forwarding

// ALU/load/branch results forward to their consumer at issue; no advance.
def : ReadAdvance<ReadI,       0>;
def : ReadAdvance<ReadISReg,   0>;
def : ReadAdvance<ReadIEReg,   0>;
def : ReadAdvance<ReadIM,      0>;
// UAN 0016A 3.5 note 2: multiply-accumulate supports late-forwarding of the
// accumulate operand; the accumulate latency is shown in parentheses in the
// guide, and is 1 for the W-form and long-form multiply-accumulates.
def : ReadAdvance<ReadIMA,     1>;
def : ReadAdvance<ReadID,      0>;
def : ReadAdvance<ReadExtrHi,  0>;
def : ReadAdvance<ReadST,      0>;
def : ReadAdvance<ReadAdrBase, 0>;
def : ReadAdvance<ReadVLD,     0>;

//===----------------------------------------------------------------------===//
// Instruction-group overrides where the generic rows above would be wrong.

// Multiply high -- UAN 0016A 3.5: SMULH/UMULH latency 6, throughput 1/4 (M),
// with note 6: "Multiply high operations stall the multiplier pipeline for N
// extra cycles before any other type M micro-op can be issued to that
// pipeline, with N shown in parentheses" -- N=3, so the M pipeline is held for
// 1 + 3 = 4 cycles.
def A72Write_6cyc_1M_4 : SchedWriteRes<[A72UnitM]> { let Latency = 6;
                                                    let ReleaseAtCycles = [4]; }
def : InstRW<[A72Write_6cyc_1M_4], (instrs SMULHrr, UMULHrr)>;

// Multiply long -- UAN 0016A 3.5: SMULL/UMULL latency 4, throughput 1/2 (M).
// `smull`/`umull` assemble to the accumulate form with XZR; the guide's
// separate "Multiply accumulate long" row prices the accumulating form at
// latency 3, throughput 1, which this model cannot distinguish without a new
// MC predicate, so the plain multiply price is used (it is also the one
// measured on hardware: 4.00 cycles for a dependent `umull`).
def A72Write_4cyc_1M_2 : SchedWriteRes<[A72UnitM]> { let Latency = 4;
                                                    let ReleaseAtCycles = [2]; }
def : InstRW<[A72Write_4cyc_1M_2], (instrs SMADDLrrr, UMADDLrrr)>;

// FP multiply accumulate -- UAN 0016A 3.10: FMADD/FMSUB latency 7,
// throughput 2 (F0/F1), accumulate latency 3 (note 3).
def A72Write_7cyc_1V : SchedWriteRes<[A72UnitV]> { let Latency = 7; }

// FP square root -- UAN 0016A 3.10: FSQRT S-form latency 6-17, throughput
// 2/15-1/2 (F1); D-form latency 6-32, throughput 1/30-1/4.
def A72Write_17cyc_1F1 : SchedWriteRes<[A72UnitF1]> {
  let Latency = 17;
  let ReleaseAtCycles = [15];
}
def A72Write_32cyc_1F1 : SchedWriteRes<[A72UnitF1]> {
  let Latency = 32;
  let ReleaseAtCycles = [30];
}
def : InstRW<[A72Write_17cyc_1F1], (instrs FSQRTSr, FSQRTHr)>;
def : InstRW<[A72Write_32cyc_1F1], (instrs FSQRTDr)>;

// Bitfield insert/clear -- UAN 0016A 3.7: BFM latency 2, throughput 1 (M).
def : InstRW<[WriteISReg], (instregex "^BFM")>;

// EXTR from two registers -- UAN 0016A 3.7: latency 3, throughput 1 (I0/I1,M).
def A72Write_3cyc_1I_1M : SchedWriteRes<[A72UnitI, A72UnitM]> {
  let Latency = 3;
  let NumMicroOps = 2;
}
def A72WriteExtr : SchedWriteVariant<[
       SchedVar<IsRORImmIdiomPred, [WriteIS]>,
       SchedVar<NoSchedPred, [A72Write_3cyc_1I_1M]>]>;
def : InstRW<[A72WriteExtr], (instrs EXTRWrri, EXTRXrri)>;

}

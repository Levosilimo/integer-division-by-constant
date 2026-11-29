
#include "llvm/ADT/APInt.h"
#include "llvm/Support/DivisionByConstantInfo.h"
#include <cstdio>
#include <cstdlib>

using namespace llvm;

int main(int argc, char **argv)
{
 if (argc < 3) {
 fprintf(stderr, "usage: %s lo hi\n", argv[0]);
 return 2;
 }
 const unsigned lo = (unsigned)strtoul(argv[1], 0, 0);
 const unsigned hi = (unsigned)strtoul(argv[2], 0, 0);
 for (unsigned d = lo; d <= hi; d++) {
 if (d < 2)
 continue;
 APInt D(32, d);
 const UnsignedDivisionByConstantInfo m =
 UnsignedDivisionByConstantInfo::get(D, 0,
 false,
 true);
 if (m.Widen)
 printf("%u,umulh,0x%llx,0,0\n", d, (unsigned long long)m.Magic.getZExtValue());
 else
 printf("%u,umull,0x%llx,%u,%u\n", d, (unsigned long long)m.Magic.getZExtValue(),
 m.PreShift, 32 + m.PostShift);
 }
 return 0;
}

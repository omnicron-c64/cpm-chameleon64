# Paths used by the build and test scripts (sourced, not run).
# Everything that is not part of this repository lives under extern/ by
# default; set the variables in the environment to use other locations.
: "${C:=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"   # this repository
: "${EXTERN:=$C/extern}"
: "${RUNCPM:=$EXTERN/RunCPM}"     # RunCPM source tree, built: RunCPM/RunCPM and CCP/CCP-DR.*
: "${DRI:=$EXTERN/cpm3bin}"       # DRI CP/M 3 binaries (GENCPM.COM, *.SPR, utilities)
: "${ZPM:=$EXTERN/zpm3n10}"       # ZPM3 BDOS (optional with BDOS=dri)
: "${ZCCP:=$EXTERN/zccp0293}"     # ZCCP (optional)
: "${KAYPRO:=$EXTERN/kaypro}"     # Kaypro disk images for the IMGWRITE tests (optional)
: "${GSX:=$EXTERN/gsx}"           # GSX-80 source (DRI) and GSXTEST (optional, not distributed)
: "${WORK:=/tmp}"                 # scratch space for RunCPM runs

# Innovus 25.10 on the lab Ubuntu hosts: the CIC wrapper misses the RHEL9 system libs Cadence ships, libXp & co
# (copied from host6 ~/.local/lib/xp), and its gcc-12 libstdc++ is older than what Ubuntu libheif needs.
source /path/to/tools/innovus.sh >/dev/null 2>&1
export LD_LIBRARY_PATH=$HOME/.local/lib/xp:/path/to/tools/RHEL9:${LD_LIBRARY_PATH:-}
export CDS_SKIP_OS_CHECK_ON_STARTUP=1 LD_PRELOAD=/usr/lib/x86_64-linux-gnu/libstdc++.so.6

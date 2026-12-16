import Foundation

/// The few figures `HostCapacity` judges a Linux host by, read once with a POSIX sh
/// script. One `key value…` line each; a host that is not Linux prints nothing.
public struct HostSample: Sendable, Equatable {
    public var cpuCount = 1
    /// The 1-minute load.
    public var load: Double?
    public var memTotalBytes: UInt64 = 0
    public var memAvailableBytes: UInt64 = 0
    public var swapTotalBytes: UInt64 = 0
    public var swapUsedBytes: UInt64 = 0
    /// herdr's cgroup: memory its panes use (anon + kernel) and its cap.
    /// Nil when herdr runs without a cap.
    public var agentsMemBytes: UInt64?
    public var agentsMemLimitBytes: UInt64?

    public init() {}

    public init?(output: String) {
        var mem: [String: UInt64] = [:]
        for line in output.split(separator: "\n") {
            let fields = line.split(separator: " ")
            guard fields.count >= 2 else { continue }
            switch fields[0] {
            case "ncpu": cpuCount = max(1, Int(fields[1]) ?? 1)
            case "load": load = Double(fields[1])
            case "mem" where fields.count == 3: mem[String(fields[1])] = UInt64(fields[2])
            case "agentcg" where fields.count == 3:
                if let used = UInt64(fields[1]), let limit = UInt64(fields[2]), limit > 0 {
                    agentsMemBytes = used
                    agentsMemLimitBytes = limit
                }
            default: break
            }
        }
        // /proc/meminfo reports kB.
        func bytes(_ key: String) -> UInt64 { (mem[key] ?? 0) * 1024 }
        memTotalBytes = bytes("MemTotal")
        guard memTotalBytes > 0 else { return nil }
        // MemAvailable needs Linux 3.14+ and is missing in some containers; without
        // it, estimate as free + buffers + page cache rather than reading 0 free.
        let available = mem["MemAvailable"] != nil
            ? bytes("MemAvailable") : bytes("MemFree") + bytes("Buffers") + bytes("Cached")
        memAvailableBytes = min(memTotalBytes, available)
        swapTotalBytes = bytes("SwapTotal")
        swapUsedBytes = swapTotalBytes - min(swapTotalBytes, bytes("SwapFree"))
    }

    static let script = #"""
PATH=/usr/bin:/bin:/usr/sbin:/sbin; export PATH
LC_ALL=C; export LC_ALL
[ "$(uname -s)" = Linux ] || exit 0
echo "ncpu $(getconf _NPROCESSORS_ONLN)"
read l1 _ < /proc/loadavg; echo "load $l1"
while read k v _; do
  case $k in MemTotal:|MemAvailable:|MemFree:|Buffers:|Cached:|SwapTotal:|SwapFree:) echo "mem ${k%:} $v";; esac
done < /proc/meminfo
# Only our own herdr: on a shared host another user's server has its own cap.
hp=
for p in $(ps -eo pid=,args= | awk '$2 ~ /(^|\/)herdr$/ && $3 == "server" {print $1}'); do
  if [ -O "/proc/$p" ]; then hp=$p; break; fi
done
if [ -n "$hp" ]; then
  cg=$(sed -n 's/^0:://p' "/proc/$hp/cgroup" 2>/dev/null)
  if [ -n "$cg" ] && [ -r "/sys/fs/cgroup$cg/memory.max" ]; then
    mx=$(cat "/sys/fs/cgroup$cg/memory.max")
    if [ "$mx" != max ]; then
      used=$(awk '$1=="anon"||$1=="kernel"{s+=$2} END{print s+0}' "/sys/fs/cgroup$cg/memory.stat" 2>/dev/null)
      echo "agentcg ${used:-0} $mx"
    fi
  fi
fi
exit 0
"""#
}

extension Device {
    /// Whether the app can run a POSIX sh command there: not on Windows hosts, nor
    /// over tailcat, which carries only the herdr socket.
    public var allowsShellCommands: Bool { !isTailcat && osID?.lowercased() != "windows" }
}

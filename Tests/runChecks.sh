#!/bin/bash
# Run from any directory on macOS with Xcode. An optional server checkout
# (with dependencies installed) enables the loopback client/server test.
set -euo pipefail
if [[ $# -gt 0 ]]; then
    server="$(cd "$1" && pwd)"
fi
cd "$(dirname "$0")/.."
out="$(mktemp -d "${TMPDIR:-/tmp}/agenda-checks.XXXXXXXX")"
trap 'rm -rf -- "$out"' EXIT
run_check() {
    local name="$1"
    shift
    xcrun swiftc "$@" "Tests/${name}.swift" -o "$out/$name"
    "$out/$name"
}
schedule=(Shared/Course.swift Shared/CourseSchedule.swift)
models=("${schedule[@]}" Shared/AgendaColor.swift MikeAgenda/Models/{AgendaDate,APIResponse,Item,Category,Checklist,Renewal,Cycle,Project,MTRTrainStatus}.swift)
run_check CourseScheduleChecks "${schedule[@]}"
run_check AlarmLogicChecks MikeAgenda/Alarms/AlarmModels.swift
run_check AlarmSchedulingChecks MikeAgenda/Alarms/AlarmScheduling.swift
run_check HIDChecks MikeAgenda/Models/HIDChipInfo.swift
run_check TrainTicketChecks -default-isolation MainActor "${schedule[@]}" \
    MikeAgenda/Models/TrainTicket.swift MikeAgenda/Services/TrainTicketService.swift
xcrun swiftc -default-isolation MainActor "${models[@]}" MikeAgenda/ConnectionProfile.swift \
    MikeAgenda/Models/{PortFlowData,CheckInCapture}.swift MikeAgenda/Services/LatestRead.swift \
    Tests/MobileContractChecks.swift -o "$out/models"
for timezone in Asia/Hong_Kong America/Los_Angeles UTC; do
    TZ="$timezone" "$out/models" -AppleLocale ar_SA -AppleLanguages '(ar)'
done

if [[ $# -gt 0 ]]; then
    xcrun swiftc -default-isolation MainActor "${models[@]}" MikeAgenda/Services/APIClient.swift \
        MikeAgenda/ViewModels/DashboardViewModel.swift Tests/ClientServerChecks.swift -o "$out/client"
    /usr/bin/python3 - "$server" "$out/client" <<'PY'
import os, subprocess, sys
server = subprocess.Popen(['node', 'tests/mobileContracts.js', '--serve'], cwd=sys.argv[1],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True,
                          env=dict(os.environ, TZ='America/Los_Angeles'))
try:
    address = server.stdout.readline().strip()
    if not address.startswith('http://127.0.0.1:'):
        raise RuntimeError('The temporary server did not start')
    subprocess.run([sys.argv[2], address], env=dict(os.environ, TZ='Asia/Hong_Kong'), check=True, timeout=45)
finally:
    server.communicate('\n', timeout=10)
if server.returncode:
    raise SystemExit(server.returncode)
PY
fi

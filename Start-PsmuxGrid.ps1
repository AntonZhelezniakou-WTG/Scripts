param(
	[string]$SessionName = "grid"
)

$ErrorActionPreference = "Stop"

$psmux = "psmux.exe"

& $psmux has-session -t $SessionName 2>$null
if ($LASTEXITCODE -eq 0) {
	& $psmux attach -t $SessionName
	exit
}

& $psmux new-session -d -s $SessionName

& $psmux split-window -v -p 50 -t "$SessionName`:0"

& $psmux select-pane -U -t "$SessionName`:0"
& $psmux split-window -h -p 75 -t "$SessionName`:0"
& $psmux split-window -h -p 66 -t "$SessionName`:0"
& $psmux split-window -h -p 50 -t "$SessionName`:0"

& $psmux select-pane -D -t "$SessionName`:0"
& $psmux split-window -h -p 75 -t "$SessionName`:0"
& $psmux split-window -h -p 66 -t "$SessionName`:0"
& $psmux split-window -h -p 50 -t "$SessionName`:0"

& $psmux select-pane -t "$SessionName`:0.0"
& $psmux attach -t $SessionName
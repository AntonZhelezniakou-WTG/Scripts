#!/bin/bash
# Each link in ~/.local/bin runs one command. Keep unrelated files at installation.
set -eu
self=$(readlink -f "${BASH_SOURCE[0]}")
scripts=$(dirname "$(dirname "$self")")
name=$(basename "$0")
commands=(branches clone commit create CWPump delete DeleteMerged drop fetch get pull PullAll PullAllSetup pump purge push repo
	sql-browse sql-connection sql-database stash)

install_link() {
	local target=$1 link=$folder/$2
	if [[ -e $link || -L $link ]]; then
		if [[ $(readlink -f "$link") != "$target" ]]; then
			echo "Kept existing file $link. Cannot install $2." >&2
			return 1
		fi
		return 0
	fi
	ln -s -- "$target" "$link"
}

if [[ $name == wsl-command.sh ]]; then
	[[ ${1-} == --install ]] || { echo "Usage: $0 --install [folder]" >&2; exit 2; }
	folder=${2:-$HOME/.local/bin}
	mkdir -p -- "$folder"
	code=0
	for command in AspectReview Impl Investigate Issue Patchback UatDoc DefectCause OpenTaskPR ResumeAgent \
		FinishReview FinishAnswers FinishTriage FinishPatchback CompleteReview AddQuestionTask TakeTask ReplyPR \
		GetContext GetWI-Context GetPR GetAspectPR GetAspectTaskPR GetReviewTaskPR ReviewPR EdiLogin board GetWIs aa; do
		install_link "$self" "$command" || code=1
	done
	for command in "${commands[@]}"; do
		names=("$command")
		if [[ $command != "${command,,}" ]]; then names+=("${command,,}"); fi
		for alias in "${names[@]}"; do
			install_link "$self" "$alias" || { code=1; continue; }
			install_link "$scripts/Common/wsl-command.ps1" "$alias.ps1" || code=1
		done
	done
	if (( ! code )); then echo "The commands of $scripts are in $folder."; fi
	exit "$code"
fi

for command in "${commands[@]}"; do
	if [[ $name == "$command" || $name == "${command,,}" ]]; then
		name=$command
		case ${1-} in
			--help|-h|-\?)
				# These commands have no -Help.
				case $name in
					delete) echo "Usage: delete <branch> | <worktree name> | <worktree path>"; exit 0 ;;
					drop) echo "Usage: drop latest"; exit 0 ;;
					fetch) echo "Usage: fetch"; exit 0 ;;
					get) echo "Usage: get repository [-NoCache] [-AsKey]"; exit 0 ;;
				esac
				shift; set -- -Help "$@" ;;
		esac
		break
	fi
done

windows_path() {
	# The work volume is mounted as W: on the host. Use its local drive path.
	if [[ $1 == /mnt/work/* && -f /mnt/work/.cw-volume-id ]]; then
		printf 'W:/%s\n' "${1#/mnt/work/}"
	else
		wslpath -w "$1"
	fi
}

case $name in
	sql-browse|sql-connection|sql-database)
		# DPAPI and Windows authentication require the Windows user. Keep the terminal
		# attached for fzf and hidden input. Never pass arguments through cmd or -Command.
		command -v pwsh.exe >/dev/null || { echo "SQL profiles require Windows PowerShell 7 (pwsh.exe) in WSL." >&2; exit 1; }
		script=$(windows_path "$scripts/$name.ps1")
		args=()
		while (( $# )); do
			case ${1,,} in
				-storepath|--storepath)
					(( $# >= 2 )) && [[ $2 =~ [^[:space:]] ]] || { echo "Missing -StorePath directory." >&2; exit 1; }
					path=$2
					case $path in
						[A-Za-z]:[\\/]*|\\\\*) ;;
						*) path=$(realpath -m -- "$path")
						   path=$(windows_path "$path") ;;
					esac
					args+=(-StorePath "$path")
					shift 2 ;;
				*) args+=("$1"); shift ;;
			esac
		done
		exec pwsh.exe -NoLogo -NoProfile -File "$script" "${args[@]}" ;;
	branches|delete|get|pull|stash)
		# A positional argument can also be the name of a directory in this checkout.
		if [[ $# == 1 && $1 != -* ]]; then
			case $name in
				branches) set -- -Branch "$1" ;;
				delete) set -- -Target "$1" ;;
				get) set -- -Command "$1" ;;
				pull) set -- -Target "$1" ;;
				stash) set -- -Action "$1" ;;
			esac
		fi ;;
esac

# Settings of this computer, such as the GitHub account of a folder. The file can read $name and the arguments.
settings=${XDG_CONFIG_HOME:-$HOME/.config}/Scripts/env.sh
if [[ -r $settings ]]; then source "$settings"; fi
exec pwsh -NoProfile -File "$scripts/$name.ps1" "$@"

#!/bin/bash
# Runs a script of the scripts folder as a command of bash in WSL, as the .cmd files do in Windows. Each command is a link
# to this file with the name of its script: FinishReview starts FinishReview.ps1. rboard and the agents then find the
# commands on PATH.
#
#   Common/wsl-command.sh --install [folder]
#
# makes the links in the folder (~/.local/bin). A file of another program with the name of a command stays.
set -u
self=$(readlink -f "${BASH_SOURCE[0]}")
scripts=$(dirname "$(dirname "$self")")
name=$(basename "$0")

if [[ $name == wsl-command.sh ]]; then
	[[ ${1-} == --install ]] || { echo "Usage: $0 --install [folder]" >&2; exit 2; }
	folder=${2:-$HOME/.local/bin}
	mkdir -p "$folder"
	code=0
	for command in AspectReview Impl Investigate Issue Patchback UatDoc DefectCause OpenTaskPR ResumeAgent \
		FinishReview FinishAnswers FinishTriage FinishPatchback CompleteReview AddQuestionTask TakeTask ReplyPR \
		GetContext GetPR GetAspectPR GetAspectTaskPR GetReviewTaskPR EdiLogin; do
		link=$folder/$command
		if [[ -e $link || -L $link ]] && [[ $(readlink -f "$link") != "$self" ]]; then
			echo "$link is another file: the command $command has no link." >&2
			code=1
			continue
		fi
		ln -sfn "$self" "$link"
	done
	echo "The commands of $scripts are in $folder."
	exit $code
fi

exec pwsh -NoProfile -File "$scripts/$name.ps1" "$@"

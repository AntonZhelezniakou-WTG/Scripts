# A child process cannot change the directory of its parent shell.
# Source this file in interactive Bash. The executables also work without it.
scripts_change_directory() {
	local program=$1 file result=0 target
	shift
	file=$(mktemp) || return
	command "$program" "$@" -CdFile "$file" || result=$?
	if [[ $result == 0 && -s $file ]]; then
		target=$(<"$file")
		builtin cd -- "$target" || result=$?
	fi
	rm -f -- "$file"
	return "$result"
}

clone() { scripts_change_directory clone "$@"; }
repo() { scripts_change_directory repo "$@"; }
clone.ps1() { scripts_change_directory clone "$@"; }
repo.ps1() { scripts_change_directory repo "$@"; }

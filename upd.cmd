@echo off
setlocal

set "GITEXTENSIONS_EXE=C:\Program Files\GitExtensions\GitExtensions.exe"
rem git merge master --no-edit

:merge_master
git status --porcelain | findstr /v "^??" >nul 2>&1
if errorlevel 1 goto :do_merge

echo [warn] Local uncommitted changes detected:
git status --short
echo.

where fzf >nul 2>&1
if errorlevel 1 (
    echo [error] fzf is not installed. Run: winget install fzf
    exit /b 1
)

set "MENU=%TEMP%\upd_menu.txt"
set "CHOICE=%TEMP%\upd_choice.txt"
> "%MENU%" (
    echo Stash and reapply after merge
    echo Reset --hard ^(discard local changes^)
    echo Abort upd
)
fzf --style=minimal --no-input --disabled --height=40%% --no-info --layout=reverse --pointer=">" --gutter=" " --color="pointer:green,fg+:green:bold,bg+:-1" --header="Choose action:" --header-first < "%MENU%" > "%CHOICE%"

set "GOTO_TARGET=:dirty_abort"
findstr /b /c:"Stash" "%CHOICE%" >nul 2>&1 && set "GOTO_TARGET=:dirty_stash"
findstr /b /c:"Reset" "%CHOICE%" >nul 2>&1 && set "GOTO_TARGET=:dirty_reset"
del "%MENU%" "%CHOICE%" 2>nul
goto %GOTO_TARGET%

:dirty_abort
echo [info] Aborting upd.
exit /b 1

:dirty_reset
echo [info] Resetting working tree...
git reset --hard || ( echo Reset failed.& exit /b 1 )
goto :do_merge

:dirty_stash
echo [info] Stashing local changes...
git stash push -u -m "upd auto-stash" || ( echo Stash failed.& exit /b 1 )
set "STASH_DONE=1"
goto :do_merge

:do_merge
echo [info] Merging master (quiet)...
git merge master --no-edit --quiet --no-stat
if errorlevel 1 (
	echo [warn] Merge conflicts detected. Gathering conflict files...
	setlocal EnableDelayedExpansion
	set "CONFLICT_FILES="
	for /f "tokens=2 delims= " %%I in ('git status --porcelain ^| findstr /r "^UU"') do (
		set "CONFLICT_FILES=!CONFLICT_FILES! %%I"
	)
	endlocal & set "CONFLICT_FILES=%CONFLICT_FILES%"

	if exist "%GITEXTENSIONS_EXE%" (
		echo [info] Launching GitExtensions mergeconflicts UI...
		"%GITEXTENSIONS_EXE%" mergeconflicts
	) else (
		echo [info] Resolve conflicts manually, then continue here.
	)

:WAIT_FOR_RESOLVE
	choice /c RA /m "Conflicts unresolved. R=Re-check, A=Abort merge"
	if errorlevel 2 (
		echo [info] Aborting merge...
		git merge --abort
		exit /b 1
	)

	git status --porcelain | findstr /r "^UU" >nul 2>&1
	if not errorlevel 1 (
		echo [info] Conflicts still present. Retry or abort.
		goto :WAIT_FOR_RESOLVE
	)

	echo [info] Conflicts resolved. Committing if needed...
	git diff --cached --exit-code >nul 2>&1
	if errorlevel 1 (
		git add . && git commit -m "Merged master. Conflicts resolved in:%CONFLICT_FILES%" || (
			echo Commit failed.& exit /b 1
		)
	)
) else (
	git diff --staged --exit-code >nul 2>&1
	if not errorlevel 1 (
		rem nothing to commit
	) else (
		git commit -m "Merged master (no conflicts)" || ( echo Commit failed.& exit /b 1 )
	)
)

if defined STASH_DONE (
	echo [info] Reapplying stashed changes...
	git stash pop
)

:copying_binaries_from_master
rem --- bin is always copied (overwrite allowed) ---
xcopy "C:\git\WiseTechGlobal\CargoWise\Bin\*" ".\Bin\" /E /I /Y
if %ERRORLEVEL% GEQ 8 exit /b %ERRORLEVEL%
robocopy "C:\git\WiseTechGlobal\CargoWise\.paket" ".\.paket" /E /COPY:DAT /R:3 /W:5 /NJH /NJS
robocopy "C:\git\WiseTechGlobal\CargoWise\paket-files" ".\paket-files" /E /COPY:DAT /R:3 /W:5 /NJH /NJS
robocopy "C:\git\WiseTechGlobal\CargoWise\packages" ".\packages" /E /COPY:DAT /R:3 /W:5 /NJH /NJS
robocopy "C:\git\WiseTechGlobal\CargoWise\.config" ".\.config" /E /COPY:DAT /R:3 /W:5 /NJH /NJS
rem robocopy "C:\git\WiseTechGlobal\CargoWise\.idea" ".\.idea" /E /COPY:DAT /R:3 /W:5 /NJH /NJS

rem --- everything else: copy only newer files ---
if /I not "%~1"=="full" goto :end
robocopy "C:\git\WiseTechGlobal\CargoWise\.github" ".\.github" /E /COPY:DAT /R:3 /W:5 /NJH /NJS
rem xcopy "C:\git\WiseTechGlobal\CargoWise\.github" ".\.github" /E /I /Y

rem :copying_additional_binaries_from_master
rem xcopy "C:\git\WiseTechGlobal\CargoWise\publish" ".\publish" /E /I /Y
rem xcopy "C:\git\WiseTechGlobal\CargoWise\TestResults" ".\TestResults" /E /I /Y

:end
set "ROOT_REPO=C:\git\WiseTechGlobal\CargoWise"
set "PAKET_INSTALL=0"
if exist "%ROOT_REPO%\.upd-paket-install" set "PAKET_INSTALL=1"

if "%PAKET_INSTALL%"=="1" (
    echo [info] Checking paket.lock files for differences...
    setlocal EnableDelayedExpansion
    set "ROOT_REPO=C:\git\WiseTechGlobal\CargoWise"
    set "WORKTREE=%CD%"
    for /r . %%F in (paket.lock) do (
        set "DIR=%%~dpF"
        set "SKIP=0"
        if not "!DIR:\bin\=!"=="!DIR!" set "SKIP=1"
        if not "!DIR:\obj\=!"=="!DIR!" set "SKIP=1"
        if not "!DIR:\packages\=!"=="!DIR!" set "SKIP=1"
        if not "!DIR:\testdata\=!"=="!DIR!" set "SKIP=1"
        if "!SKIP!"=="0" (
            set "FULL=%%~fF"
            set "REL=!FULL:%WORKTREE%\=!"
            if exist "%%~dpFpaket.dependencies" (
                if not exist "%ROOT_REPO%\!REL!" (
                    echo [info] paket.lock only in worktree: !REL!
                    pushd "%%~dpF"
                    dotnet paket install
                    popd
                ) else (
                    fc /b "%%~fF" "%ROOT_REPO%\!REL!" >nul 2>&1
                    if errorlevel 1 (
                        echo [info] paket.lock changed: !REL!
                        pushd "%%~dpF"
                        dotnet paket install
                        popd
                    )
                )
            )
        )
    )
    endlocal
)

if exist "C:\git\WiseTechGlobal\CargoWise\.additional.upd.cmd" (
    echo [info] Calling .additional.upd.cmd from root repo...
    call "C:\git\WiseTechGlobal\CargoWise\.additional.upd.cmd"
)

if exist ".additional.upd.cmd" (
if exist ".additional.upd.cmd" (
    echo [info] Calling .additional.upd.cmd from worktree...
    call ".additional.upd.cmd"
)

pause

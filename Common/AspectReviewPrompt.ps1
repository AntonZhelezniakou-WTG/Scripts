# Builds the first message of the agent sessions of AspectReview. AspectReviewPane.ps1 starts it in the background when
# the tab is divided, with the path of a temp JSON file, which this script deletes:
#   template      The prompt file: Prompts\Aspect review.md, Prompts\Code review.md with -Code, Prompts\Answer
#                 questions.md with -Questions, or Prompts\PR review.md with -PullRequest.
#   mode          aspect: the pull requests of the aspect reviews are under review, and the other pull requests of the
#                 task are in the message for information. code: the pull requests of the task that GetReviewTaskPR
#                 puts under review are under review, and its otherPullRequests are in the message for information.
#                 questions: as code, but the agents answer the questions of the Question task, from its notes, which
#                 this script saves in Questions.md of runFolder; there can be no pull request. pr: the pull requests of
#                 -PullRequest are under review, without a task.
#   job           The job of the task or of -WorkItem, such as WI01137849, or $null.
#   task          The key of the task, or $null with -PullRequest.
#   pullRequests  The links of the pull requests under review.
#   otherPullRequests  With mode code or questions: the links of the pull requests of the task for information.
#   aspects       The aspects of the pull requests under review.
#   aspectReviews With mode aspect: the aspect reviews with a pull request under review, each with aspect, link, target,
#                 pullRequests (the links), source (pullRequestSource of GetAspectTaskPR: crikey, or target, repository,
#                 or submission when Crikey gave no pull request for the data of the aspect), and files (path, status,
#                 and checkedIn). This script saves all files in AspectData.md of runFolder.
#   name          The name of the sessions, such as "WI01118777 — Code review".
#   jobFolder     The folder of the job (Get-JobFolder in Common\Pave.ps1), or $null.
#   runFolder     The folder of this review in Review\ of the job folder, or $null. The agents exchange their results
#                 there.
#   scriptsRoot   The folder of GetReviewTaskPR, GetContext, and GetPR.
#   pwsh          The PowerShell program of these commands.
#   deadline      Optional: the seconds for these commands (default 720), for tests.
#   agentFolder   The folder of the agents, where CodexSession.ps1 starts the Codex session.
#   kinds         The kinds of the review, such as Code review, for run.json.
#   taskType      The type of the task, such as CBC, or $null; workflow: the key of its workflow, or $null.
#   round         The round of the review: 1, or one more than the earlier review that it continues.
#   continue      $null for a new review; fork when the sessions continue the earlier review in forks, in a new folder;
#                 resume when they continue the unfinished earlier review of the same task, in its folder.
#   deep          Whether the review is deep (AspectReview -Deep), for run.json.
#   previous      The earlier review, or $null: folder, createdAt, task, round, relation (task: the same task; workflow:
#                 another task of the same type in the workflow, such as the gate of an iteration; pr: a pull request
#                 of this review), finished (both files of the exchange are DONE), and pullRequests (url, head).
#   repeatTemplate, continueTemplate  Prompts\Repeat review.md, and Prompts\Continue review.md (Prompts\Continue
#                 questions.md with -Questions).
#   targets       For each session: file (the prompt file that its pane waits for), agent (Codex or Claude), partner
#                 (the other agent, or $null), start (new, fork, or resume), session (the ID of the Claude session; for
#                 Codex the ID of a resumed session, or $null), and forkFrom (the session of the fork, or $null).
#   gemini        The role review of Gemini (Get-GeminiRole of Common\AgentQuota.ps1), or $null: the third review. In a
#                 new review with a copy of a pull request, this script writes Prompt_Gemini.md from geminiTemplate
#                 (Prompts\Gemini review.md) with the values of the agents, and Gemini.json with the state queued, and
#                 starts Common\GeminiReview.ps1 in a hidden window, with geminiSchema (Prompts\Gemini
#                 review.schema.json): Gemini reviews the same pull requests alone, while the agents review.
# The Codex session comes from CodexSession.ps1 (a new session or a fork), at the same time as the commands: its result
# goes into <file>.session, { id; forked; error }, before the prompt, and the pane resumes that session. A fork that fails
# gives a new session, which gets the whole prompt.
# For an aspect review, it reads all pull requests of the task with GetReviewTaskPR, under review and for information:
# the links in the task notes, or in the notes of the last completed SH0 task, of an SH0 task that is not completed, or
# of an earlier task of the same type.
# At the same time, GetContext saves the context of the job (a work item, an incident, or a project), and GetPR saves a
# copy of each pull request under review, in the folder of the job with a job number. GetContext and GetReviewTaskPR run
# with -NoLogin: AspectReview has just read ediProd, and a
# sign-in would need a window. The folder of the review gets run.json (the review, the copies of the pull requests with
# their commits, and the sessions), the prompts, and the notes of the earlier reviews as they are at the start.
#
# The template gets these values:
#   {PR}               The pull requests under review.
#   {ASPECT}           The aspects of the pull requests under review.
#   {ASPECT_DATA}      For each aspect review: its link, its target, its pull requests, the files of its data in Crikey
#                      with their statuses (the first $aspectFileLimit, the rows that are not accepted first), and where
#                      its pull requests come from when Crikey gave none.
#   {WI}               The job.
#   {TASK}             The ediProd link of the review task.
#   {WI_CONTEXT}       Where the context of the job is, or how to get it.
#   {CLONES}           The local clone of each repository of the pull requests under review, one line each
#                      (Get-RepositoryFolder).
#   {OTHER_PRS}        The other pull requests of the task, for information, one line each.
#   {PARTNER}          The other agent.
#   {PR_COPIES}        The folder of the copy of each pull request under review, one line each.
#   {EXCHANGE}         The section on the exchange with the partner: the folder of the review, the two files, the
#                      sessions, and the commits that both sessions pin.
#   {KNOWLEDGE_READ}   The notes of the earlier reviews of the job, when they exist.
#   {KNOWLEDGE_WRITE}  The notes that the agent writes at the end, for the next review.
#   {RESULT_FILE}      The result file that the agent writes at the end (Common\ReviewResult.ps1), and its check with
#                      FinishReview -Check: the top pane publishes it with a key. In mode questions: the answer file
#                      (Common\AnswerResult.ps1), and its check with FinishAnswers -Check.
#   {QUESTIONS}        In mode questions: the notes of the Question task, quoted, with their links, or where to find the
#                      questions without them.
#   {THIRD}            The section on the third review of Gemini, when it started: its files, and how the agents check
#                      its findings after their own results and name them in their result files.
#   {DESIGN_DOCS}      The section of Prompts\Design documents.md (Get-DesignDocumentRules): what the agent does
#                      when a design document (a DBD, an HLD, or a PRD) needs a change or an answer of its author.
# With an earlier review (continue fork), also these values:
#   {REPEAT_KIND}      The kind of the repeated review, such as the gate of an iteration.
#   {PREVIOUS}         The earlier review: its folder, time, round, task, and whether its exchange is finished.
#   {CHANGES}          For each pull request: the heads then and now, and the changes since then from GetPR -Since.
#   {RESULT}           In Prompts\Repeat review.md: the section "## Результат" of the template of the review, to its end.
# A new session of a repeated review gets the template of the review, with the section "## Повторное ревью" of
# Prompts\Repeat review.md at the line {REPEAT}; a fork gets Prompts\Repeat review.md. A resumed session gets Prompts\
# Continue review.md, with {PARTNER}, {RUN_FOLDER}, {OWN_FILE}, and {PEER_FILE}, and the commands do not run.
# A line with a placeholder without a value is left out. Without {OTHER_PRS}, the text from the line "----" on is left
# out too. Each prompt file is written at once, so that a pane never reads a part of it. The files are written also when
# the top pane has closed: the agent panes can still wait for them, and AspectReview deletes old files. On a problem,
# the prompt keeps the values that are known.
param(
	[Parameter(Mandatory)]
	[string]$RequestFile
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
Set-StrictMode -Off
$PSNativeCommandUseErrorActionPreference = $false
. (Join-Path $PSScriptRoot 'common.ps1')

$utf8 = [Text.UTF8Encoding]::new($false)

# Starts a script of the scripts folder in a PowerShell of its own, which writes into two temp files. Returns
# { Process; Output; Errors }.
function Start-Script {
	param([string]$Name, [string[]]$Arguments)
	# AspectReview deletes the aspect-review-* files of earlier days: a file stays when a child process still holds it.
	$tempBase = Join-Path ([IO.Path]::GetTempPath()) "aspect-review-$([guid]::NewGuid().ToString('N'))"
	$output = "$tempBase.out"
	$errors = "$tempBase.err"
	[IO.File]::WriteAllText($output, '')
	[IO.File]::WriteAllText($errors, '')
	$all = @('-NoProfile', '-NonInteractive', '-File', "`"$(Join-Path $request.scriptsRoot $Name)`"") + @($Arguments)
	$process = Start-Process $request.pwsh -ArgumentList $all -RedirectStandardOutput $output -RedirectStandardError $errors -NoNewWindow -PassThru
	# Without the handle, the process object can lose the exit code when the process ends.
	$null = $process.Handle
	[pscustomobject]@{ Process = $process; Output = $output; Errors = $errors }
}

# Waits for a script of Start-Script until the deadline, and stops it then. Returns { Code; Output; Errors }: Code is -1
# when the script did not end in time.
function Wait-Script {
	param([object]$Run)
	try {
		$milliseconds = [Math]::Max(1000, [int](($deadline - $clock.Elapsed.TotalSeconds) * 1000))
		if ($Run.Process.WaitForExit($milliseconds)) {
			$code = $Run.Process.ExitCode
		} else {
			# With its child processes, such as the GetPR runs of GetContext.
			try { $Run.Process.Kill($true) } catch { }
			$code = -1
		}
		[pscustomobject]@{
			Code = $code
			Output = @(Get-Content -LiteralPath $Run.Output -Encoding utf8 -ErrorAction SilentlyContinue)
			Errors = @(Get-Content -LiteralPath $Run.Errors -Encoding utf8 -ErrorAction SilentlyContinue)
		}
	} finally {
		Remove-Item -LiteralPath $Run.Output, $Run.Errors -ErrorAction SilentlyContinue
	}
}

# Waits for GetReviewTaskPR. Returns the links of its pull requests, under review and for information.
function Complete-OtherPullRequests {
	param([object]$Run)
	$result = Wait-Script $Run
	$record = try { ($result.Output -join "`n") | ConvertFrom-Json } catch { $null }
	@(@($record.pullRequests) + @($record.otherPullRequests) | ForEach-Object { [string]$_.url })
}

# The links that are not under review, each once.
function Select-OtherPullRequests {
	param([string[]]$Urls)
	$seen = [System.Collections.Generic.HashSet[string]]::new([string[]]@($request.pullRequests), [StringComparer]::OrdinalIgnoreCase)
	@($Urls | Where-Object { $_ -and $seen.Add($_) })
}

# Waits for GetContext. Returns the text for {WI_CONTEXT}.
function Complete-JobContext {
	param([object]$Run)
	$result = Wait-Script $Run
	$code = $result.Code
	$folder = @($result.Output | Where-Object { $_.Trim() }) | Select-Object -Last 1
	$reason = @($result.Errors | Where-Object { $_.Trim() }) | Select-Object -Last 1
	# The files of the job have the kind of the job at the start of their names, such as CS_Workflows.md.
	$kind = $request.job -replace '\d+$'
	if ($code -in 0, 2 -and $folder -and (Test-Path -LiteralPath $folder.Trim() -PathType Container)) {
		# For the prompt of Gemini, which runs no command.
		$script:jobContextFolder = $folder.Trim()
		return "описание, переписка, заметки, eDocs и workflow с их задачами (``$($kind)_Workflows.md``) сохранены в папке ``$($folder.Trim())``; если папки нет или в ней нет нужного, сохрани контекст командой ``GetContext $($request.job)``."
	}
	if ($code -eq -1) { $reason = 'GetContext did not end in time' }
	"контекст не удалось сохранить автоматически$(if ($reason) { " ($($reason.Trim()))" }). Сохрани его командой ``GetContext $($request.job)``."
}

# Waits for the GetPR runs. Returns for each pull request under review: Url, Folder, Head, MergeBase, and Error.
function Complete-PullRequestCopies {
	param([object[]]$Runs)
	foreach ($item in $Runs) {
		$copy = [pscustomobject]@{ Url = $item.Url; Folder = $null; Head = $null; MergeBase = $null; Since = $null; Error = 'GetPR did not start' }
		try {
			if ($item.Run) {
				$result = Wait-Script $item.Run
				$folder = @($result.Output | Where-Object { $_.Trim() }) | Select-Object -Last 1
				# GetContext can save a copy of the same pull request at the same time: the read waits until no GetPR
				# writes the copy.
				$data = if ($result.Code -in 0, 2 -and $folder) { Read-PullRequestCopy $folder.Trim() ([Math]::Max(5, [int]($deadline - $clock.Elapsed.TotalSeconds))) }
				if ($data) {
					$copy.Folder = $folder.Trim()
					$copy.Head = $data.pullRequest.headOid
					$copy.MergeBase = $data.pullRequest.mergeBaseOid
					$copy.Since = $data.since
					$copy.Error = $null
				} elseif ($result.Code -eq -1) {
					$copy.Error = 'GetPR did not end in time'
				} else {
					$copy.Error = (@($result.Errors | Where-Object { $_ -match '^GetPR: ' }) | Select-Object -Last 1) ?? 'GetPR could not save it'
				}
			}
		} catch {
			$copy.Error = $_.Exception.Message
		}
		$copy
	}
}

# The lines of {PR_COPIES}.
function Format-Copies {
	param([object[]]$Copies)
	$lines = @(foreach ($copy in $Copies) {
		if ($copy.Folder) { "  - $($copy.Url): ``$($copy.Folder)``" } else { "  - $($copy.Url): копию сохранить не удалось ($($copy.Error.Trim())), читай этот PR через ``gh``" }
	})
	if ($lines.Count) { $lines -join "`n" }
}

# The section {EXCHANGE} for a session. The prompt makes the folder of the review and the files of the exchange binding,
# gives the sessions, and pins the commits of the pull requests for both sessions.
function Format-Exchange {
	param([object]$Target, [object[]]$Copies)
	$own = Join-Path $request.runFolder "Comm_$($Target.agent).md"
	$peer = Join-Path $request.runFolder "Comm_$($Target.partner).md"
	$lines = [System.Collections.Generic.List[string]]::new()
	$lines.Add('## Обмен с напарником')
	$lines.Add('')
	$lines.Add("Обменивайся результатами с $($Target.partner) по протоколу WTG ``C:\git\WiseTechGlobal\.knowledge\.agents\review-exchange.md`` (``external-pair-v2``). Папку и файлы обмена для этого ревью задаю я, они обязательны:")
	$lines.Add('')
	$lines.Add("- Папка обмена, ``ExchangeRoot`` в заголовке: ``$($request.runFolder)``. Не создавай файлы обмена ни в клонах репозиториев, ни в ``%TEMP%``, ни в других папках.")
	$lines.Add("- Твой файл: ``$own``. Пиши только в него.")
	$lines.Add("- Файл напарника: ``$peer``. Только читай его.")
	$lines.Add('- Других файлов обмена не создавай: ни копий, ни архивов, ни файлов `Peer` или `Partner`. Эта папка ревью новая. Прошлые ревью этой задачи лежат в соседних папках: их обмен не продолжай.')
	$own = $sessionIds[$Target.agent]
	$peerId = $sessionIds[$Target.partner]
	$ownText = if ($own) { "``$own``, это ID этой сессии $($Target.agent)" } else { "ID этой сессии $($Target.agent)" }
	$peerText = if ($peerId) { "``$peerId``, это ID сессии $($Target.partner)" } else { "``Session`` из заголовка файла $($Target.partner)" }
	$lines.Add("- ``Session`` в твоём заголовке: $ownText. ``PeerSession``: $peerText.")
	if ($starts[$Target.agent] -eq 'fork') { $lines.Add("- Эта сессия — форк сессии прошлого ревью ``$($Target.forkFrom)``: в заголовке пиши её новый ID, а не прошлый.") }
	$pins = @(foreach ($copy in $Copies) {
		$pin = "PR: $($copy.Url)$(if ($copy.Head) { " Head: $($copy.Head)" })$(if ($copy.MergeBase) { " MergeBase: $($copy.MergeBase)" })"
		"``$pin``$(if (-not $copy.Head -or -not $copy.MergeBase) { ', недостающие SHA определи сам' })"
	})
	if ($pins.Count -eq 1) {
		$lines.Add("- Закреплённый контекст в заголовке: $($pins[0]).")
	} elseif ($pins.Count) {
		$lines.Add('- Одна пара файлов обмена на все PR этого ревью. В заголовке вместо строк `PR`, `Head` и `MergeBase` пиши строку на каждый PR, в этом порядке:')
		foreach ($pin in $pins) { $lines.Add("  - $pin") }
		$lines.Add('  В маркерах `REVIEW_READY` и `REVIEW_DONE` значения `head=` и `base=`: SHA через запятую, в том же порядке.')
	}
	$lines -join "`n"
}

# The line of {KNOWLEDGE_WRITE} for a session.
function Format-KnowledgeWrite {
	param([object]$Target)
	$file = Join-Path $review "Knowledge_$($Target.agent).md"
	"- В конце, после завершения обмена, перепиши свой файл заметок ``$file`` для следующих ревью этой задачи. Файл напарника не меняй. Перед записью перечитай свой файл: его могло изменить другое ревью этой задачи. До 50 строк, разделы: что проверено (PR и head), решения, находки (открытые, исправленные, отклонённые и почему), факты об изменении, что проверить в следующий раз. Перенеси из прошлой версии то, что ещё верно, и убери устаревшее."
}

# The line of {RESULT_FILE} for a session: the result file of the agent (Common\ReviewResult.ps1), which FinishReview
# publishes with a key of the top pane, and its check.
function Format-ResultFile {
	param([object]$Target)
	$file = Join-Path $request.runFolder "Result_$($Target.agent).json"
	$script = Join-Path $request.scriptsRoot 'FinishReview.ps1'
	$command = "pwsh -NoProfile -File $(ConvertTo-AgentQuoted $script) $(ConvertTo-AgentQuoted $request.runFolder) -Agent $($Target.agent)"
	"- Когда обмен с напарником закончен, запиши итог ещё и в файл ``$file`` в JSON: ``outcome`` — предлагаемое действие, ``pass``, ``iteration`` или ``question``; ``reason`` — почему, одно-два предложения по-русски; ``pullRequests`` — для каждого PR ревью ``url`` и ``head``: ``pullRequest.headOid`` из ``pr.json`` его копии, по диффу которой ты ставишь строки; ``comments`` — каждый предлагаемый комментарий: ``pullRequest`` (ссылка PR), ``path`` и ``line`` (номер строки в файле, в новой версии для ``side`` ``RIGHT``, в старой для ``LEFT`` у удалённой строки; строка должна быть в куске диффа этой копии; ``startLine`` для нескольких строк одного куска) или без ``path`` и ``line`` для комментария PR, ``weight`` — ``required``, ``optional`` или ``question``, и ``body`` — английский текст для публикации. Проверь файл командой ``$command -Check`` и исправляй, пока она не скажет, что файл хорош. По этому файлу я опубликую комментарии и завершу ревью клавишей в верхней панели; если итог изменится, перепиши файл. Если я попрошу выполнить действие в чате: ``$command -Action <Pass|Iteration|Question> -WhatIf``, а после моего подтверждения то же с ``-Yes`` вместо ``-WhatIf``."
}

# The line of {RESULT_FILE} of a run of questions (mode questions): the answer file of the agent
# (Common\AnswerResult.ps1), which FinishAnswers publishes with a key of the top pane, and its check.
function Format-AnswersFile {
	param([object]$Target)
	$file = Join-Path $request.runFolder "Answers_$($Target.agent).json"
	$script = Join-Path $request.scriptsRoot 'FinishAnswers.ps1'
	$command = "pwsh -NoProfile -File $(ConvertTo-AgentQuoted $script) $(ConvertTo-AgentQuoted $request.runFolder) -Agent $($Target.agent)"
	"- Когда обмен с напарником закончен, запиши ответы ещё и в файл ``$file`` в JSON: ``answers`` — по одному на каждый вопрос: ``question`` — вопрос, как его задали, на его языке (публикация его цитирует); ``questionRu`` — вопрос по-русски, коротко; ``answerRu`` — ответ по-русски; ``body`` — английский текст ответа для публикации; ``source`` — куда идёт ответ: ``thread`` — ответом в ветке обсуждения вопроса (тогда ``pullRequest`` — ссылка PR и ``thread`` — ID ветки ``PRRT_…`` из ``Threads.md`` или ``pr.json`` копии PR), ``comment`` — общим комментарием PR (``pullRequest``), ``notes`` — в заметки задачи, для вопроса без PR; ``url`` — ссылка на вопрос, если она есть. ``summary`` — итог по-русски, одно предложение. Проверь файл командой ``$command -Check`` и исправляй, пока она не скажет, что файл хорош. По этому файлу я опубликую ответы и закрою задачу кнопкой в верхней панели. Если ответы изменятся после нашего обсуждения, перепиши файл. Если я попрошу сделать это в чате: ``$command -Action <PublishComplete|Publish|Complete> -WhatIf``, а после моего подтверждения то же с ``-Yes`` вместо ``-WhatIf``."
}

# The notes of the Question task of a run of questions, as text: Text, or Error when ediProd does not give them.
function Read-QuestionNotes {
	param([string]$TaskId)
	try {
		$session = Open-PaveTaskSession -Command 'AspectReview' -NoLogin
		try {
			$html = Read-PaveTaskNotes $session $TaskId -NotFound "ediProd has no task $TaskId." -Command 'AspectReview'
		} finally {
			Close-GlowSession $session
		}
		$text = ((ConvertFrom-PaveNotesHtml $html) -split '\r?\n' | ForEach-Object { $_.TrimEnd() }) -join "`n"
		[pscustomobject]@{ Text = ($text -replace "(`n){3,}", "`n`n").Trim(); Error = $null }
	} catch {
		[pscustomobject]@{ Text = $null; Error = $_.Exception.Message }
	}
}

# The value of {QUESTIONS}: the notes of the Question task, as they are in Questions.md of the folder of the run, and
# their links; or what to do without them.
function Format-Questions {
	param([object]$Notes, [string]$File)
	if ($Notes.Error) { return "Заметки задачи прочитать не удалось ($($Notes.Error.Trim())). Прочитай их сам: файл заметок задач в папке контекста задачи или ``edi task notes``. Если вопросов там нет, они в PR." }
	if (-not $Notes.Text) { return 'В заметках задачи нет текста. Вопросы — в PR: ветки обсуждений, тексты ревью и комментарии, которые ждут ответа автора PR (`Threads.md` и `Conversation.md` копии PR, или `ReplyPR <PR> -Unanswered`).' }
	$quoted = @($Notes.Text -split "`n" | ForEach-Object { if ($_) { "> $_" } else { '>' } }) -join "`n"
	$links = @([regex]::Matches($Notes.Text, 'https?://[^\s<>"]+') | ForEach-Object { $_.Value.TrimEnd('.', ',', ';', ')', ']') } | Select-Object -Unique)
	$lines = [System.Collections.Generic.List[string]]::new()
	$lines.Add("Заметки задачи$(if ($File) { " (сохранены в ``$File``)" }):")
	$lines.Add('')
	$lines.Add($quoted)
	if ($links.Count) {
		$lines.Add('')
		$lines.Add('Ссылки из заметок: на них может быть часть вопросов, например ветка обсуждения или ревью PR.')
		foreach ($link in $links) { $lines.Add("- $link") }
	}
	$lines -join "`n"
}

# The files of an aspect that the message shows. AspectData.md of the folder of the review has all of them.
$aspectFileLimit = 30

# The value of {ASPECT_DATA}: for each aspect review, a line with its link, its target, its pull requests, and the
# numbers of its files; its files with their statuses, the rows that are not accepted first, at most Limit of them (0:
# all); and where its pull requests come from when Crikey gave none. File is the file with all files, for the line of
# the files that the message leaves out. An aspect review without files whose pull requests Crikey gave gets no lines.
function Format-AspectData {
	param([object[]]$AspectReviews, [int]$Limit, [string]$File)
	$statuses = @{ PEN = 'Pending'; ACC = 'Accepted'; REJ = 'Rejected' }
	$lines = [System.Collections.Generic.List[string]]::new()
	foreach ($review in @($AspectReviews | Where-Object { $_ })) {
		$open = [System.Collections.Generic.List[object]]::new()
		$rest = [System.Collections.Generic.List[object]]::new()
		# Not $file: PowerShell names do not change with the letter case, and File is a parameter.
		foreach ($row in @($review.files | Where-Object { $_ -and $_.path })) {
			if (-not $row.checkedIn -and $row.status -in 'PEN', 'REJ') { $open.Add($row) } else { $rest.Add($row) }
		}
		$files = @($open) + @($rest)
		$urls = @($review.pullRequests | Where-Object { $_ })
		$took = if ($urls.Count -gt 1) { 'взяты' } else { 'взят' }
		$source = switch ([string]$review.source) {
			'target' { "Crikey не связал эти файлы с PR: PR $took из submission DAT по цели аспекта." }
			'repository' { "Crikey не связал эти файлы с PR, и у цели аспекта нет PR в submission DAT: PR $took по репозиторию цели." }
			'submission' {
				$reason = if ($review.target) { 'у репозитория цели аспекта нет PR в submission DAT' } else { 'у аспекта нет цели' }
				"Crikey не связал эти файлы с PR, и $($reason): под ревью все PR submission. Определи, какие их изменения меняют данные аспекта."
			}
		}
		if (-not $files.Count -and -not $source) { continue }
		$head = "  - $(if ($review.aspect) { "«$($review.aspect)»: " })$($review.link)"
		if ($review.target) { $head += ", цель ``$($review.target)``" }
		if ($urls.Count) { $head += ", PR $($urls -join ', ')" }
		$lines.Add("$head. Файлов: $($files.Count)$(if ($files.Count) { ", не принятых: $($open.Count)" }).")
		$shown = @(if ($Limit -gt 0) { $files | Select-Object -First $Limit } else { $files })
		foreach ($row in $shown) {
			$status = $statuses[[string]$row.status] ?? [string]$row.status
			$lines.Add("    - ``$($row.path)``$(if ($status) { " — $status" })$(if ($row.checkedIn) { ', checked in' })")
		}
		if ($shown.Count -lt $files.Count) {
			# A statement of its own: in a subexpression of a string, PowerShell does not parse a string that ends with ``".
			$place = if ($File) { ": все файлы в ``$File``" }
			$lines.Add("    - …и ещё $($files.Count - $shown.Count)$place.")
		}
		if ($source) { $lines.Add("    - $source") }
	}
	if (-not $lines.Count) { return $null }
	$first = '- Данные аспекта в Crikey: строки таблицы Aspect Data со статусом каждой в Crikey. Обычно строка — это файл, изменения которого аспект отдаёт на ревью, и её ключ — путь файла от корня репозитория цели аспекта. По аспекту проверяй в первую очередь изменения этих файлов.'
	(@($first) + @($lines)) -join "`n"
}

# The lines of {CLONES}: the local clone of each repository of the pull requests, in the order of the pull requests.
function Format-Clones {
	param([string[]]$Urls)
	$seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
	$lines = @(foreach ($url in $Urls) {
		if ($url -notmatch '^https://github\.com/([^/]+)/([^/]+)/pull/\d+') { continue }
		$owner, $repository = $Matches[1], $Matches[2]
		if (-not $seen.Add("$owner/$repository")) { continue }
		$folder = Get-RepositoryFolder $owner $repository
		if ($folder) { "   - $($owner)/$($repository): ``$folder``" } else { "   - $($owner)/$($repository): локальный клон не найден" }
	})
	if ($lines.Count) { $lines -join "`n" }
}

# A part of a template: from the line of the heading to the next heading of the same level, or with ToEnd to the end.
function Get-TemplateSection {
	param([string]$Template, [string]$Heading, [switch]$ToEnd)
	$lines = $Template -split '\r?\n'
	$start = [array]::IndexOf([string[]]$lines, $Heading)
	if ($start -lt 0) { return $null }
	$end = $lines.Count
	if (-not $ToEnd) { for ($index = $start + 1; $index -lt $lines.Count; $index++) { if ($lines[$index] -match '^## ') { $end = $index; break } } }
	(($lines[$start..($end - 1)]) -join "`n").TrimEnd()
}

# The first 10 characters of a SHA.
function Get-ShortSha {
	param([string]$Sha)
	if ($Sha) { $Sha.Substring(0, [Math]::Min(10, $Sha.Length)) }
}

# The value of {REPEAT_KIND}.
function Format-RepeatKind {
	switch ($request.previous.relation) {
		'task' { 'продолжение ревью этой задачи' }
		'workflow' { 'ревью новой задачи того же workflow, обычно гейта итерации, которую создало прошлое ревью' }
		default { if ($request.task) { 'прошлое ревью этих PR было по другой задаче' } else { 'продолжение прошлого ревью этих PR' } }
	}
}

# The value of {PREVIOUS}.
function Format-Previous {
	$previous = $request.previous
	$parts = [System.Collections.Generic.List[string]]@("``$($previous.folder)``")
	$time = [datetime]::MinValue
	if ([datetime]::TryParse([string]$previous.createdAt, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal -bor [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$time)) {
		$parts.Add($time.ToLocalTime().ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture))
	}
	$parts.Add("раунд $([int]($previous.round ?? 1))")
	if ($previous.task -and $previous.task -eq $request.task) {
		$parts.Add('та же задача ревью')
	} elseif ($previous.task) {
		$parts.Add("задача $paveLinkBase/ProcessTaskForJob/$($previous.task)?lang=en-gb")
	}
	$parts.Add($(if ($previous.finished) { 'обмен закончен' } else { 'обмен не закончен' }))
	"$($parts -join ', '). В папке файлы обмена ``Comm_Codex.md`` и ``Comm_Claude.md`` с итогами и промпты ``Prompt_*.md``."
}

# The value of {CHANGES}: for each pull request, the heads then and now and the changes since then.
function Format-Changes {
	param([object[]]$Copies)
	$lines = @(foreach ($copy in $Copies) {
		$old = $earlierHeads[$copy.Url]
		if (-not $old) { "  - $($copy.Url): этого PR в прошлом ревью не было, ревьюй его целиком."; continue }
		if (-not $copy.Folder) { "  - $($copy.Url): копию сохранить не удалось. Прошлый head ``$old``: сравни изменения сам."; continue }
		$since = $copy.Since
		$move = "head ``$(Get-ShortSha $old)`` → ``$(Get-ShortSha $copy.Head)``"
		$inPullRequest = @($since.files | Where-Object { $_.inPullRequest }).Count
		$gone = @($since.files | Where-Object { -not $_.inPullRequest }).Count
		$base = if ($since.mergeBaseChanged) { ' В PR влита базовая ветка или PR перенесён на неё: в изменениях есть и её правки в файлах PR.' }
		$status = [string]$since.status
		if ($status -eq 'same') {
			"  - $($copy.Url): head не изменился (``$(Get-ShortSha $copy.Head)``)."
		} elseif ($status -eq 'ahead') {
			"  - $($copy.Url): $move, новых коммитов: $(@($since.commits).Count), изменённых файлов PR: $inPullRequest$(if ($gone) { ", файлов, которые ушли из PR: $gone" }).$base"
		} elseif ($status -eq 'rewritten') {
			"  - $($copy.Url): $move, история переписана (rebase или force-push): проверь PR целиком.$(if ($since.diff) { ' Дифф от прошлого head есть в `since\`.' })$base"
		} else {
			"  - $($copy.Url): $move, изменения после прошлого head прочитать не удалось: сравни их сам."
		}
	})
	$lines += @(foreach ($url in @($earlierHeads.Keys)) { if ($url -notin $reviewedUrls) { "  - $($url): был в прошлом ревью, сейчас не на ревью." } })
	if ($lines.Count) { $lines -join "`n" }
}

# The section {THIRD} for the agents: where the state and the result of Gemini are, and how they check its findings. It
# ends with an empty line: the line {THIRD} of a template comes right before the next heading.
function Format-Third {
	$state = Join-Path $request.runFolder 'Gemini.json'
	$result = Join-Path $request.runFolder 'Result_Gemini.json'
	@(
		'## Третье мнение: Gemini'
		''
		"Те же PR независимо ревьюит Gemini: без панели, без обмена и только на чтение. Его запустил я. Состояние — в ``$state``: ``state`` — ``queued``, ``waiting``, ``running``, ``done``, ``failed`` или ``skipped``, причина в ``reason``. Итог — в ``$result``: находки с ID ``G1``, ``G2``… в ``comments``, что он проверил — в ``checked``."
		''
		'- Не читай итог Gemini, пока не записал свой независимый итог (`READY` в файле обмена).'
		'- Потом, если `state` — `done`, проверь каждую находку Gemini по коду, как утверждение напарника: прими её или отклони с причиной. Принятую находку включи в свой итог как свою, со своим весом и текстом. В файле обмена называй находки по их ID. Номера строк у Gemini бывают неточными.'
		'- Если Gemini ещё работает (`queued`, `waiting` или `running`), продолжай обмен и посмотри снова перед записью файла итога. После вашего консенсуса жди его не дольше 5 минут.'
		'- При `failed` или `skipped` работай без него.'
		'- В файле итога добавь поле `gemini`: если итог Gemini был — `accepted` (ID находок, которые вошли в твой итог) и `rejected` (ID остальных), каждая находка ровно в одном из них; иначе `state` из `Gemini.json`. Проверка файла итога это сверяет.'
		''
	) -join "`n"
}

# Starts the third review (see gemini at the head of this file). Returns the section {THIRD}, or $null when it did not
# start: then Gemini.json tells why.
function Start-GeminiReview {
	$statusFile = Join-Path $request.runFolder 'Gemini.json'
	try {
		# The values of the agents, without the commands in them: Gemini only reads files.
		$geminiValues = $values.Clone()
		$geminiValues.WI_CONTEXT = if ($script:jobContextFolder) { "описание, переписка, заметки и eDocs сохранены в папке ``$($script:jobContextFolder)``." } elseif ($request.job) { 'контекст задачи не сохранён: опирайся на описания PR.' }
		$text = Format-Prompt ([IO.File]::ReadAllText($request.geminiTemplate)) $geminiValues
		[IO.File]::WriteAllText((Join-Path $request.runFolder 'Prompt_Gemini.md'), $text, $utf8)
		Write-AgentFile $statusFile (ConvertTo-Json -InputObject ([ordered]@{ state = 'queued'; role = $request.gemini.Name; model = $request.gemini.Model; minutes = $request.gemini.Minutes; startedAt = (Get-AgentNow) }))
		# AspectReview deletes the aspect-review-* files of earlier days; GeminiReview.ps1 deletes its request at once.
		$file = Join-Path ([IO.Path]::GetTempPath()) "aspect-review-$([guid]::NewGuid().ToString('N')).gemini.json"
		$runner = [ordered]@{ runFolder = $request.runFolder; directory = $request.agentFolder; role = $request.gemini; schemaFile = $request.geminiSchema }
		[IO.File]::WriteAllText($file, (ConvertTo-Json -InputObject $runner -Depth 4), $utf8)
		# A window of its own: Gemini goes on when the tab closes.
		$null = Start-HiddenPwsh $request.pwsh (Join-Path $PSScriptRoot 'GeminiReview.ps1') @('-RequestFile', $file)
		Format-Third
	} catch {
		$failed = [ordered]@{ state = 'failed'; reason = "The third review did not start: $($_.Exception.Message)"; role = $request.gemini.Name; model = $request.gemini.Model; startedAt = (Get-AgentNow); endedAt = (Get-AgentNow) }
		try { Write-AgentFile $statusFile (ConvertTo-Json -InputObject $failed) } catch { }
		$null
	}
}

# Waits for CodexSession.ps1. Returns { id; forked; error }.
function Complete-CodexSession {
	param([object]$Run)
	$result = Wait-Script $Run
	$line = @($result.Output | Where-Object { $_.Trim() }) | Select-Object -Last 1
	$session = if ($line) { try { $line | ConvertFrom-Json } catch { $null } }
	if ($session) { return $session }
	$reason = if ($result.Code -eq -1) { 'CodexSession.ps1 did not end in time.' } else { 'CodexSession.ps1 gave no result.' }
	[pscustomobject]@{ id = $null; forked = $false; error = $reason }
}

# The template with the values. A line with a placeholder without a value is left out; without {OTHER_PRS}, the text
# from the line "----" on too.
function Format-Prompt {
	param([string]$Template, [hashtable]$Values)
	$Template = ConvertTo-PlatformText $Template
	$lines = [System.Collections.Generic.List[string]]::new()
	foreach ($line in ($Template -split '\r?\n')) {
		if (-not $Values['OTHER_PRS'] -and $line.Trim() -eq '----') { break }
		# The evaluator runs in a scope of its own: it marks a missing value in the script scope.
		$text = [regex]::Replace($line, '\{([A-Z_]+)\}', {
			param($match)
			$name = $match.Groups[1].Value
			if (-not $Values.ContainsKey($name)) { return $match.Value }
			if (-not $Values[$name]) { $script:missing = $true; return '' }
			$Values[$name]
		})
		if ($script:missing) { $script:missing = $false; continue }
		$lines.Add($text)
	}
	# No empty lines at the start, as a line left out there leaves them, and at the end, as the text before "----" does.
	while ($lines.Count -and -not $lines[0].Trim()) { $lines.RemoveAt(0) }
	while ($lines.Count -and -not $lines[$lines.Count - 1].Trim()) { $lines.RemoveAt($lines.Count - 1) }
	$lines -join "`n"
}

# The panes wait 15 minutes for their prompt: the commands end before that. A request can give a shorter deadline in
# seconds, for tests.
$clock = [System.Diagnostics.Stopwatch]::StartNew()
$request = [IO.File]::ReadAllText($RequestFile) | ConvertFrom-Json
$deadline = if ($request.deadline -gt 0) { [double]$request.deadline } else { 12 * 60 }
Remove-Item -LiteralPath $RequestFile -ErrorAction SilentlyContinue
$script:missing = $false
$reviewedUrls = @($request.pullRequests | Where-Object { $_ } | ForEach-Object { [string]$_ })
$otherUrls = @()
$copies = @()
$resume = $request.continue -eq 'resume'
$repeat = $request.continue -eq 'fork' -and $request.previous
# The heads of the earlier review: GetPR saves the changes since them.
$earlierHeads = @{}
if ($repeat) { foreach ($item in @($request.previous.pullRequests)) { if ($item.url -and $item.head) { $earlierHeads[[string]$item.url] = [string]$item.head } } }
$starts = @{}
foreach ($target in @($request.targets)) { if ($target.agent) { $starts[$target.agent] = $(if ($target.start) { [string]$target.start } else { 'new' }) } }
$sessionIds = @{}
foreach ($target in @($request.targets)) { if ($target.agent -and $target.session) { $sessionIds[$target.agent] = [string]$target.session } }
$codexTarget = @($request.targets | Where-Object { $_.agent -eq 'Codex' })[0]
$codexSession = $null
# The Codex session starts first: it takes some seconds, while the commands run.
$codexRun = $null
if ($codexTarget -and -not $resume) {
	# A quoted folder that ends with \ would escape its quote on the command line.
	$folder = [string]$request.agentFolder
	if ($folder.EndsWith([IO.Path]::DirectorySeparatorChar)) { $folder += '.' }
	$codexArguments = @('-Directory', "`"$folder`"", '-Name', "`"$($request.name -replace '"', "'")`"")
	if ($codexTarget.forkFrom) { $codexArguments += '-ForkFrom', [string]$codexTarget.forkFrom }
	$codexRun = try { Start-Script 'Common\CodexSession.ps1' $codexArguments } catch { $null }
	if (-not $codexRun) { $codexSession = [pscustomobject]@{ id = $null; forked = $false; error = 'CodexSession.ps1 did not start.' } }
}
$review = if ($request.jobFolder) { Join-Path $request.jobFolder 'Review' }
# The notes of the earlier reviews as they are before the agents start, which write them again at the end.
$knowledge = @(if ($review) { foreach ($agent in 'Codex', 'Claude') { Join-Path $review "Knowledge_$agent.md" } }) | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf }
if ($request.runFolder -and -not $resume) { foreach ($file in $knowledge) { try { Copy-Item -LiteralPath $file -Destination $request.runFolder } catch { } } }
$knowledgeFiles = @($knowledge | ForEach-Object { '`' + $_ + '`' }) -join ', '
# The folder that GetContext saved (Complete-JobContext), for the prompt of Gemini.
$jobContextFolder = $null
$values = @{
	PR = ($reviewedUrls -join ', ')
	ASPECT = (@($request.aspects | Where-Object { $_ }) -join ', ')
	ASPECT_DATA = $null
	WI = $request.job
	TASK = $(if ($request.task) { "$paveLinkBase/ProcessTaskForJob/$($request.task)?lang=en-gb" })
	WI_CONTEXT = $null
	CLONES = $null
	OTHER_PRS = $null
	PARTNER = $null
	PR_COPIES = $null
	EXCHANGE = $null
	KNOWLEDGE_READ = $(if ($knowledge.Count) { "Прочитай заметки прошлых ревью этой задачи: $knowledgeFiles. Это подсказки, а не факты: сверяй их с текущим кодом. Отклонённое раньше не поднимай снова без новых доводов." })
	KNOWLEDGE_WRITE = $null
	REPEAT = $null
	RESULT = $null
	REPEAT_KIND = $null
	PREVIOUS = $null
	CHANGES = $null
	RUN_FOLDER = $request.runFolder
	OWN_FILE = $null
	PEER_FILE = $null
	RESULT_FILE = $null
	QUESTIONS = $null
	THIRD = $null
	DESIGN_DOCS = Get-DesignDocumentRules
}
try {
	$template = [IO.File]::ReadAllText($request.template)
	# A resumed session gets only the message of the continuation: the commands do not run.
	if (-not $resume) {
		# GetReviewTaskPR, GetContext, and GetPR run at the same time. GetContext reads work items, incidents, and projects.
		$isJob = $request.job -match '^(?:WI|CS|PRJ)\d'
		$context = if ($isJob) { try { Start-Script 'GetContext.ps1' @($request.job, '-NoLogin') } catch { $null } }
		$others = if ($request.mode -eq 'aspect' -and $request.task) { try { Start-Script 'GetReviewTaskPR.ps1' @($request.task, '-Format', 'Json', '-NoLogin') } catch { $null } }
		# The copies of the pull requests go into the folder of the job, which only a job number names.
		$jobArguments = if ($request.job -match '^(?:WI|CS|PRJ)\d{5,}$') { @('-Job', $request.job) } else { @() }
		$copyRuns = @(foreach ($url in $reviewedUrls) {
			$sinceArguments = if ($earlierHeads[$url]) { @('-Since', $earlierHeads[$url]) } else { @() }
			[pscustomobject]@{ Url = $url; Run = $(try { Start-Script 'GetPR.ps1' (@($url) + $jobArguments + $sinceArguments) } catch { $null }) }
		})
		# The questions of a Question task: its notes, saved in the folder of the run, while the commands run.
		if ($request.mode -eq 'questions' -and $request.task) {
			$notes = Read-QuestionNotes $request.task
			$questionsFile = if ($request.runFolder -and $notes.Text) { Join-Path $request.runFolder 'Questions.md' }
			if ($questionsFile) { try { [IO.File]::WriteAllText($questionsFile, $notes.Text, $utf8) } catch { $questionsFile = $null } }
			$values.QUESTIONS = Format-Questions $notes $questionsFile
		}
		if ($others) { $otherUrls = @(Select-OtherPullRequests @(try { Complete-OtherPullRequests $others } catch { })) }
		# With -Code and -Questions, AspectReview gives them from its GetReviewTaskPR.
		if ($request.mode -in 'code', 'questions') { $otherUrls = @(Select-OtherPullRequests @($request.otherPullRequests)) }
		$copies = @(Complete-PullRequestCopies $copyRuns)
		if ($request.job) {
			$values.WI_CONTEXT = if ($context) { try { Complete-JobContext $context } catch { $null } }
			if (-not $values.WI_CONTEXT) {
				$values.WI_CONTEXT = if ($isJob) { "сохрани контекст задачи командой ``GetContext $($request.job)``." } else { "прочитай описание и заметки $($request.job) в ediProd, например через edi CLI." }
			}
		}
	}
} catch {
	$template = $null
}
if ($codexRun) { $codexSession = try { Complete-CodexSession $codexRun } catch { [pscustomobject]@{ id = $null; forked = $false; error = $_.Exception.Message } } }
if ($resume -and $codexTarget) { $codexSession = [pscustomobject]@{ id = $(if ($codexTarget.session) { [string]$codexTarget.session }); forked = $false; error = $null } }
if ($codexSession.id) { $sessionIds['Codex'] = [string]$codexSession.id }
# A fork of Codex that failed gives a new session: it gets the whole prompt.
if ($starts['Codex'] -eq 'fork' -and -not $codexSession.forked) { $starts['Codex'] = 'new' }
$values.OTHER_PRS = if ($otherUrls.Count) { @($otherUrls | ForEach-Object { "- $_" }) -join "`n" }
$values.CLONES = try { Format-Clones $reviewedUrls } catch { $null }
$values.PR_COPIES = Format-Copies $copies
# The files of the aspects: all of them in AspectData.md of the folder of the review, and the first ones in the message.
# A resumed review keeps the message of its start.
$aspectReviews = @($request.aspectReviews | Where-Object { $_ })
if ($aspectReviews.Count -and -not $resume) {
	try {
		$all = Format-AspectData $aspectReviews 0 $null
		$aspectFile = if ($all -and $request.runFolder) { Join-Path $request.runFolder 'AspectData.md' }
		if ($aspectFile) { try { [IO.File]::WriteAllText($aspectFile, "$all`n", $utf8) } catch { $aspectFile = $null } }
		$values.ASPECT_DATA = Format-AspectData $aspectReviews $aspectFileLimit $aspectFile
	} catch { }
}
if ($repeat) {
	$values.REPEAT_KIND = try { Format-RepeatKind } catch { $null }
	$values.PREVIOUS = try { Format-Previous } catch { $null }
	$values.CHANGES = try { Format-Changes $copies } catch { $null }
}
$runFile = if ($request.runFolder) { Join-Path $request.runFolder 'run.json' }
if ($runFile -and $resume) {
	# The resumed review keeps its run.json: it gets the time of the continuation.
	try {
		$run = [IO.File]::ReadAllText($runFile) | ConvertFrom-Json -AsHashtable -DateKind String
		$run.resumedAt = @(@($run.resumedAt | Where-Object { $_ }) + [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture))
		# -Deep makes a review that continues deep: it then stays deep.
		if ($request.deep) { $run.deep = $true }
		[IO.File]::WriteAllText($runFile, (ConvertTo-Json -InputObject $run -Depth 6), $utf8)
	} catch { }
} elseif ($runFile) {
	$run = [ordered]@{
		schemaVersion = 2
		createdAt = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture)
		name = $request.name
		mode = $request.mode
		kinds = @($request.kinds)
		task = $request.task
		taskType = $request.taskType
		workflow = $request.workflow
		job = $request.job
		jobFolder = $request.jobFolder
		round = $(if ($request.round -gt 0) { [int]$request.round } else { 1 })
		# A deep review (AspectReview -Deep): Claude runs with $deepReviewClaudeOptions of Common\common.ps1.
		deep = [bool]$request.deep
		previous = $(if ($repeat) { [ordered]@{ folder = $request.previous.folder; relation = $request.previous.relation } })
		pullRequests = @($copies | ForEach-Object { [ordered]@{ url = $_.Url; folder = $_.Folder; head = $_.Head; mergeBase = $_.MergeBase; earlierHead = $earlierHeads[$_.Url]; since = $_.Since.status; error = $_.Error } })
		# The pull requests of the task for information, not under review.
		otherPullRequests = @($otherUrls)
		aspects = @($request.aspects)
		sessions = @($request.targets | ForEach-Object {
			[ordered]@{ agent = $_.agent; session = $sessionIds[$_.agent]; start = $starts[$_.agent]; forkedFrom = $(if ($starts[$_.agent] -eq 'fork') { $_.forkFrom }); exchangeFile = (Join-Path $request.runFolder "Comm_$($_.agent).md") }
		})
		# The folder of the agents: FinishReview runs a copy of the Codex session there.
		agentFolder = $request.agentFolder
	}
	try { [IO.File]::WriteAllText($runFile, (ConvertTo-Json -InputObject $run -Depth 5), $utf8) } catch { }
}
# The third review needs run.json with the copies of the pull requests: GeminiReview.ps1 checks the result against them,
# and Gemini reads only files.
if ($request.gemini -and $request.runFolder -and -not $resume -and -not $repeat -and $request.mode -ne 'questions') {
	# Not $missing: Format-Prompt uses $script:missing.
	$noCopies = @($copies | Where-Object { -not $_.Folder } | ForEach-Object { $_.Url })
	$skipped = if (-not $template) { 'the template of the review could not be read.' } elseif (-not $copies.Count -or $noCopies.Count) { "no copy of $(if ($noCopies.Count) { $noCopies -join ', ' } else { 'a pull request' }): Gemini reads only local files." }
	if ($skipped) {
		$state = [ordered]@{ state = 'skipped'; reason = $skipped; role = $request.gemini.Name; model = $request.gemini.Model; startedAt = (Get-AgentNow); endedAt = (Get-AgentNow) }
		try { Write-AgentFile (Join-Path $request.runFolder 'Gemini.json') (ConvertTo-Json -InputObject $state) } catch { }
	} else {
		$values.THIRD = Start-GeminiReview
	}
}
# The templates of a repeated review: the section of the result of the template of the review, and the section of the
# repeated review for a new session.
$repeatTemplate = $null
$repeatSection = $null
$continueTemplate = $null
if ($repeat -and $template) {
	try {
		$repeatTemplate = [IO.File]::ReadAllText($request.repeatTemplate)
		$result = Get-TemplateSection $template '## Результат' -ToEnd
		$repeatTemplate = if ($result) { $repeatTemplate.Replace('{RESULT}', $result) } else { $null }
		$repeatSection = if ($repeatTemplate) { Get-TemplateSection $repeatTemplate '## Повторное ревью' }
	} catch {
		$repeatTemplate = $null
	}
}
if ($resume) { $continueTemplate = try { [IO.File]::ReadAllText($request.continueTemplate) } catch { $null } }
foreach ($target in @($request.targets)) {
	$targetValues = $values.Clone()
	$targetValues.PARTNER = $target.partner
	$start = $starts[[string]$target.agent]
	if ($request.runFolder -and $target.partner -and $target.agent) {
		$targetValues.EXCHANGE = try { Format-Exchange $target $copies } catch { $null }
		$targetValues.OWN_FILE = Join-Path $request.runFolder "Comm_$($target.agent).md"
		$targetValues.PEER_FILE = Join-Path $request.runFolder "Comm_$($target.partner).md"
	}
	if ($review -and $target.agent) { $targetValues.KNOWLEDGE_WRITE = Format-KnowledgeWrite $target }
	if ($request.runFolder -and $request.scriptsRoot -and $target.agent) { $targetValues.RESULT_FILE = if ($request.mode -eq 'questions') { Format-AnswersFile $target } else { Format-ResultFile $target } }
	$source = if ($start -eq 'resume') {
		$continueTemplate
	} elseif ($start -eq 'fork' -and $repeatTemplate) {
		$repeatTemplate
	} elseif ($template -and $repeatSection) {
		$template.Replace('{REPEAT}', "`n$repeatSection")
	} else {
		$template
	}
	$text = if ($source) { Format-Prompt $source $targetValues } else { '' }
	# The copy of the prompt in the folder of the review shows a later review what the agents got. A resumed review keeps
	# the prompts of its start.
	if ($request.runFolder -and $target.agent -and $start -ne 'resume') { try { [IO.File]::WriteAllText((Join-Path $request.runFolder "Prompt_$($target.agent).md"), $text, $utf8) } catch { } }
	# The pane of Codex resumes the session of the file: it reads it when the prompt is there.
	if ($target.agent -eq 'Codex' -and $codexSession) { Write-AgentFile "$($target.file).session" (ConvertTo-Json -InputObject $codexSession -Compress) }
	Write-AgentFile $target.file $text
}

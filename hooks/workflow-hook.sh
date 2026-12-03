#!/usr/bin/env bash
set -u

hook_name="${1:-}"
input="$(cat)"
project_dir="${CLAUDE_PROJECT_DIR:-$(pwd)}"
preferences_file="$project_dir/artefacts/harness-preferences.md"
state_dir="${TMPDIR:-/tmp}/ai-forward-workflow-hooks"

commit_types="feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert"
conventional_subject="^(${commit_types})(\([^)]+\))?!?: .+"
conventional_in_command="(^|[\"'[:space:]]|\\\$\()(${commit_types})(\([^)]+\))?!?: [^[:space:]]"
pull_request_title="^([A-Z][A-Z0-9]+-[0-9]+ )?(${commit_types})(\([^)]+\))?!?: .+"
template_headings=("## Description" "## Testing")

turn_off_hint() {
  echo "The user can turn these off at any time by saying so: set \`$1: off\` under Hooks in artefacts/harness-preferences.md (or \`hooks: off\` for all of them), for example through /workflow-configure."
}

setting_is_off() {
  [ -f "$preferences_file" ] || return 1
  grep -Eiq "^[-*][[:space:]]*$1:[[:space:]]*off[[:space:]]*$" "$preferences_file"
}

hook_disabled() {
  setting_is_off "hooks" || setting_is_off "$1"
}

json_field() {
  printf '%s' "$input" | jq -r "$1 // empty" 2>/dev/null
}

emit_context() {
  jq -n --arg event "$1" --arg text "$2" \
    '{hookSpecificOutput: {hookEventName: $event, additionalContext: $text}}'
}

emit_deny() {
  jq -n --arg reason "$1" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
}

session_key() {
  json_field '.session_id' | tr -c 'A-Za-z0-9_-' '_'
}

command_hash() {
  printf '%s' "$(session_key)$1" | shasum | cut -d' ' -f1
}

marker_exists() {
  [ -f "$state_dir/$1" ]
}

mark() {
  mkdir -p "$state_dir" && : > "$state_dir/$1"
}

is_commit_command() {
  printf '%s' "$1" | grep -Eq '(^|[;&|[:space:]])git[[:space:]]+commit([[:space:]]|$)'
}

is_pr_create_command() {
  printf '%s' "$1" | grep -Eq '(^|[;&|[:space:]])gh[[:space:]]+pr[[:space:]]+create([[:space:]]|$)'
}

has_inline_message() {
  printf '%s' "$1" | grep -Eq '(^|[[:space:]])(-[a-zA-Z]*m|--message)([[:space:]=]|$)'
}

has_inline_body() {
  printf '%s' "$1" | grep -Eq '(^|[[:space:]])(-b|--body)([[:space:]=]|$)'
}

body_follows_template() {
  local body="$1" heading
  for heading in "${template_headings[@]}"; do
    printf '%s' "$body" | grep -Fq "$heading" || return 1
  done
}

commit_pre() {
  hook_disabled commit-hooks && return 0
  local command
  command="$(json_field '.tool_input.command')"
  is_commit_command "$command" || return 0
  has_inline_message "$command" || return 0
  printf '%s' "$command" | grep -Eq "$conventional_in_command" && return 0
  local key
  key="commit-$(command_hash "$command")"
  marker_exists "$key" && return 0
  mark "$key"
  emit_deny "This commit message does not follow the Conventional Commits convention (type(scope): description, with type one of ${commit_types//|/, }). Before committing: tell the user, offer to write the message for them from the staged changes, mention that Commitizen (\`npm run commit\`) can prompt them through it if the project has it set up, and suggest following the project's commit conventions (artefacts/conventional-commits.md in the project, otherwise the AI Forward Workflow default), or offer to help set conventions up if the project has none. If you wrote this message yourself, rewrite it to follow the convention. If the user wants it exactly as written, run the same command again and it will go through. $(turn_off_hint commit-hooks)"
}

commit_post() {
  hook_disabled commit-hooks && return 0
  local command subject
  command="$(json_field '.tool_input.command')"
  is_commit_command "$command" || return 0
  subject="$(git -C "$project_dir" log -1 --format=%s 2>/dev/null)" || return 0
  [ -n "$subject" ] || return 0
  case "$subject" in Merge\ *) return 0 ;; esac
  printf '%s' "$subject" | grep -Eq "$conventional_subject" && return 0
  emit_context PostToolUse "The commit just made has the subject \"$subject\", which does not follow the Conventional Commits convention (type(scope): description, with type one of ${commit_types//|/, }). Evaluate it against the project's commit conventions, tell the user what is wrong, and offer to fix it with \`git commit --amend\` if it has not been pushed. Do not amend without the user's agreement. $(turn_off_hint commit-hooks)"
}

pr_pre() {
  hook_disabled pr-hooks && return 0
  local command
  command="$(json_field '.tool_input.command')"
  is_pr_create_command "$command" || return 0
  has_inline_body "$command" || return 0
  body_follows_template "$command" && return 0
  local key
  key="pr-$(command_hash "$command")"
  marker_exists "$key" && return 0
  mark "$key"
  emit_deny "This PR description does not follow the PR template (Ticket, Description, Acceptance criteria and Testing sections). Before creating the PR: tell the user, offer to write the title and description for them from the branch's changes, and suggest following the project's PR conventions (artefacts/pr-template.md in the project, otherwise the AI Forward Workflow default), or offer to help set a PR template up if the project has none. If you wrote this description yourself, rewrite it to follow the template. If the user wants it exactly as written, run the same command again and it will go through. $(turn_off_hint pr-hooks)"
}

pr_post() {
  hook_disabled pr-hooks && return 0
  local command url details title body problems=""
  command="$(json_field '.tool_input.command')"
  is_pr_create_command "$command" || return 0
  url="$(printf '%s' "$input" | grep -Eo 'https://[^" \\]+/pull/[0-9]+' | head -1)"
  [ -n "$url" ] || return 0
  details="$(gh pr view "$url" --json title,body 2>/dev/null)" || return 0
  title="$(printf '%s' "$details" | jq -r '.title')"
  body="$(printf '%s' "$details" | jq -r '.body')"
  printf '%s' "$title" | grep -Eq "$pull_request_title" || problems="the title \"$title\" does not follow the convention (optional ticket key, then type(scope): description). "
  body_follows_template "$body" || problems="${problems}the description is missing sections of the PR template (Ticket, Description, Acceptance criteria, Testing). "
  [ -n "$problems" ] || return 0
  emit_context PostToolUse "The PR just created ($url) does not follow the project's PR conventions: ${problems}Tell the user what is wrong and offer to fix it with \`gh pr edit\`. Do not edit the PR without the user's agreement. $(turn_off_hint pr-hooks)"
}

pr_review() {
  hook_disabled pr-review && return 0
  local command url
  command="$(json_field '.tool_input.command')"
  is_pr_create_command "$command" || return 0
  url="$(printf '%s' "$input" | grep -Eo 'https://[^" \\]+/pull/[0-9]+' | head -1)"
  [ -n "$url" ] || return 0
  emit_context PostToolUse "The PR just created ($url) is the last step of the verification loop. Review it now: read the PR's changes with \`gh pr diff $url\`, hand the diff and the changed files to the \`code-reviewer\` subagent for a fresh read (it is read-only and cannot run gh itself), and check each finding yourself before trusting it. Then write the user a quick summary: what the PR changes in a few lines, the findings that hold up with file and line and a suggested fix, and a one-line verdict (ready to merge, or what to fix first). Do not post the summary to the PR, push fixes or merge unless the user agrees. $(turn_off_hint pr-review)"
}

quote_class="[\"']"
secret_file_pattern='(^|/)\.env(\.[^/]*)?$|\.(pem|key|p12|pfx|jks|keystore)$|(^|/)id_(rsa|dsa|ecdsa|ed25519)$'
secret_file_allowed='\.env\.(example|sample|template|dist)$'
secret_placeholder='(pattern|regex)[A-Za-z_]*[:=]|example|placeholder|changeme|change_me|your[_-]|xxxx|\$\{|\$[A-Za-z_]|process\.env|os\.environ|<[A-Za-z_ -]+>|\{\{'
secret_rule_names=("private key" "AWS access key" "GitHub token" "Slack token" "API key (sk- prefix)" "Google API key" "Stripe live key")
secret_rule_patterns=(
  '-----BEGIN [A-Z ]*PRIVATE KEY-----'
  '(AKIA|ASIA)[0-9A-Z]{16}'
  'gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{50,}'
  'xox[abprs]-[A-Za-z0-9-]{10,}'
  'sk-[A-Za-z0-9_-]{20,}'
  'AIza[0-9A-Za-z_-]{35}'
  'sk_live_[0-9A-Za-z]{16,}'
)
secret_generic_pattern="(api[_-]?key|secret|token|passw(or)?d)[A-Za-z0-9_-]*${quote_class}?[[:space:]]*[:=][[:space:]]*${quote_class}[^\"'[:space:]]{12,}${quote_class}"

own_secret_scanner_exists() {
  local file
  for file in .gitleaks.toml .gitleaksignore .trufflehog.yml .secrets.baseline .talismanrc; do
    [ -e "$project_dir/$file" ] && return 0
  done
  for file in "$project_dir/.pre-commit-config.yaml" "$project_dir"/.husky/* "$project_dir"/.github/workflows/*.y*ml; do
    [ -f "$file" ] || continue
    grep -Eqi 'gitleaks|detect-secrets|trufflehog|git-secrets|talisman|secret[-_ ]?scan' "$file" && return 0
  done
  return 1
}

secret_findings() {
  local diff="$1" names="$2" added i
  added="$(printf '%s\n' "$diff" | awk '/^\+\+\+ /{file=substr($0,7);next} /^\+/{print file "\t" substr($0,2,400)}')"
  printf '%s\n' "$names" | grep -Ei -- "$secret_file_pattern" | grep -Evi -- "$secret_file_allowed" | awk '{print $0 ": secret file"}'
  for i in "${!secret_rule_names[@]}"; do
    printf '%s\n' "$added" | grep -E -- "${secret_rule_patterns[$i]}" | cut -f1 | sort -u | awk -v rule="${secret_rule_names[$i]}" '{print $0 ": " rule}'
  done
  printf '%s\n' "$added" | grep -Ei -- "$secret_generic_pattern" | grep -Evi -- "$secret_placeholder" | cut -f1 | sort -u | awk '{print $0 ": hardcoded credential"}'
}

commit_stages_all() {
  printf '%s' "$1" | grep -Eq '(^|[[:space:]])(-[a-zA-Z]*a[a-zA-Z]*|--all)([[:space:]]|$)'
}

secret_pre() {
  hook_disabled secret-hook && return 0
  own_secret_scanner_exists && return 0
  local command diff names findings
  command="$(json_field '.tool_input.command')"
  is_commit_command "$command" || return 0
  if commit_stages_all "$command"; then
    diff="$(git -C "$project_dir" diff HEAD -U0 --no-color 2>/dev/null)"
    names="$(git -C "$project_dir" diff HEAD --name-only --diff-filter=AM 2>/dev/null)"
  else
    diff="$(git -C "$project_dir" diff --cached -U0 --no-color 2>/dev/null)"
    names="$(git -C "$project_dir" diff --cached --name-only --diff-filter=AM 2>/dev/null)"
  fi
  findings="$(secret_findings "$diff" "$names" | head -10)"
  [ -n "$findings" ] || return 0
  emit_deny "This commit looks like it contains secrets, so it was blocked (file: what matched; the values are not shown):
$findings
Do not commit them. Move each value out of the code into an environment variable or the project's secret store, read it from there, keep real values in an ignored file such as .env, and list only the variable names in .env.example. Do not print the values in your replies, logs, Jira or memory. If a value is real and has ever been pushed or shared, tell the user it must be rotated, since removing it from the code does not make it safe again. If you think this is a false positive, tell the user and let them decide; do not turn the hook off yourself. $(turn_off_hint secret-hook)"
}

secret_post() {
  hook_disabled secret-hook && return 0
  own_secret_scanner_exists && return 0
  local command subject diff names findings
  command="$(json_field '.tool_input.command')"
  is_commit_command "$command" || return 0
  subject="$(git -C "$project_dir" log -1 --format=%s 2>/dev/null)" || return 0
  case "$subject" in Merge\ *) return 0 ;; esac
  diff="$(git -C "$project_dir" show HEAD -U0 --no-color --format= 2>/dev/null)"
  names="$(git -C "$project_dir" show HEAD --name-only --format= --diff-filter=AM 2>/dev/null)"
  findings="$(secret_findings "$diff" "$names" | head -10)"
  [ -n "$findings" ] || return 0
  emit_context PostToolUse "The commit just made looks like it contains secrets (file: what matched; the values are not shown):
$findings
Do not push it. Tell the user, remove the values from the code, move them to an environment variable or the project's secret store, and offer to amend the commit with \`git commit --amend\` once they agree. If a value is real, tell the user it must be rotated. Do not print the values yourself. $(turn_off_hint secret-hook)"
}

prompt_word_count() {
  printf '%s' "$1" | wc -w | tr -d ' '
}

prompt_is_command() {
  case "$1" in /*|!*) return 0 ;; esac
  return 1
}

prompt_refine() {
  hook_disabled prompt-refinement && return 0
  local prompt
  prompt="$(json_field '.prompt')"
  prompt_is_command "$prompt" && return 0
  [ "$(prompt_word_count "$prompt")" -ge 8 ] || return 0
  local text="If the user's prompt is a non-trivial task that is missing parts of the AI Forward Workflow prompt engineering template (role/persona, task, context and constraints, output format), offer before doing the work to write a refined version of their prompt in that format, and suggest shot-examples if the task has a specific input/output shape. Show the refined prompt and ask which to use; never rewrite it silently. Say nothing if the prompt is already clear and complete or is a short follow-up in an ongoing task."
  local key="prompt-hint-$(session_key)"
  if ! marker_exists "$key"; then
    mark "$key"
    text="$text Also tell the user once, in a line, that $(turn_off_hint prompt-refinement)"
  fi
  emit_context UserPromptSubmit "$text"
}

subagent_roles() {
  hook_disabled subagent-roles && return 0
  local prompt key
  prompt="$(json_field '.prompt')"
  prompt_is_command "$prompt" && return 0
  [ "$(prompt_word_count "$prompt")" -ge 15 ] || return 0
  key="roles-$(session_key)"
  marker_exists "$key" && return 0
  mark "$key"
  emit_context UserPromptSubmit "If the multi-step agent system is on (it is by default; check artefacts/harness-preferences.md) and this prompt is a multi-part task, offer once to set up roles for the agent team related to it, as part of multi-agent orchestration with Claude Code's Agent Teams (you lead, teammates work in parallel on a shared task list): propose two to four roles, each with a one-line responsibility and the tools it needs, for example a researcher, an implementer and a reviewer. Only if the user accepts, save each role as a subagent definition at .claude/agents/<role>.md in the project (frontmatter with name, description and tools, then the role's system prompt), and make sure .claude/agents/ is listed in .gitignore so the roles stay on the user's machine; when you later spawn teammates, name these definitions as the agent type so they get the role's tools and prompt. Say nothing if the task is small. $(turn_off_hint subagent-roles)"
}

own_ci_exists() {
  local file workflow
  for file in .gitlab-ci.yml .circleci/config.yml Jenkinsfile azure-pipelines.yml .travis.yml bitbucket-pipelines.yml; do
    [ -e "$project_dir/$file" ] && return 0
  done
  for workflow in "$project_dir"/.github/workflows/*.y*ml; do
    [ -e "$workflow" ] || continue
    case "$(basename "$workflow")" in
      ai-forward-workflow-ci.yml|ai-forward-workflow-release-please.yml) ;;
      *) return 0 ;;
    esac
  done
  return 1
}

npm_test_script_is_real() {
  jq -e '.scripts.test // empty | select(contains("no test specified") | not)' "$project_dir/package.json" >/dev/null 2>&1
}

detect_test_command() {
  cd "$project_dir" || return 1
  if [ -f package.json ] && npm_test_script_is_real; then
    if [ -f pnpm-lock.yaml ]; then echo "pnpm test"
    elif [ -f yarn.lock ]; then echo "yarn test"
    else echo "npm test"
    fi
  elif [ -f go.mod ]; then echo "go test ./..."
  elif [ -f Cargo.toml ]; then echo "cargo test"
  elif [ -f pytest.ini ] || [ -f pyproject.toml ] || [ -f tox.ini ]; then echo "python -m pytest"
  elif [ -f Makefile ] && grep -Eq '^test:' Makefile; then echo "make test"
  else return 1
  fi
}

head_commit() {
  git -C "$project_dir" rev-parse HEAD 2>/dev/null
}

record_head() {
  local head
  head="$(head_commit)" || return 0
  mkdir -p "$state_dir" && printf '%s' "$head" > "$state_dir/head-$(session_key)"
}

stop_ci() {
  hook_disabled ci-hook && return 0
  [ "$(json_field '.permission_mode')" = "auto" ] || return 0
  own_ci_exists && return 0
  local session head recorded command output status failures max_iterations=5
  session="$(session_key)"
  head="$(head_commit)" || return 0
  recorded="$(cat "$state_dir/head-$session" 2>/dev/null)"
  [ -n "$recorded" ] && [ "$head" != "$recorded" ] || return 0
  command="$(detect_test_command)" || return 0
  output="$(cd "$project_dir" && sh -c "$command" 2>&1)"
  status=$?
  if [ "$status" -eq 0 ]; then
    rm -f "$state_dir/failures-$session"
    record_head
    jq -n --arg text "CI tests passed after the commit (\`$command\`)." '{systemMessage: $text}'
    return 0
  fi
  failures=$(( $(cat "$state_dir/failures-$session" 2>/dev/null || echo 0) + 1 ))
  printf '%s' "$failures" > "$state_dir/failures-$session"
  if [ "$failures" -ge "$max_iterations" ]; then
    rm -f "$state_dir/failures-$session"
    record_head
    jq -n --arg text "CI tests (\`$command\`) still fail after $max_iterations attempts. The verification loop has stopped: this needs a human, so escalate it." '{systemMessage: $text}'
    return 0
  fi
  jq -n --arg reason "This project has no CI of its own, so the workflow's local CI check ran \`$command\` after your commit and it failed (attempt $failures of $max_iterations). Fix the failures, commit the fix and stop again; this is the verification loop. Last output:
$(printf '%s' "$output" | tail -40)
$(turn_off_hint ci-hook)" '{decision: "block", reason: $reason}'
}

token_log_file="$project_dir/artefacts/token-log.jsonl"
baselines_file="$project_dir/artefacts/token-baselines.md"

baseline_value() {
  local value
  value="$(grep -Ei "^[-*][[:space:]]*$1:[[:space:]]*[0-9]+" "$baselines_file" 2>/dev/null | head -1 | sed -E 's/.*:[[:space:]]*([0-9]+).*/\1/')"
  printf '%s' "${value:-$2}"
}

token_track() {
  setting_is_off hooks && return 0
  setting_is_off token-tracking && return 0
  local transcript turn line
  transcript="$(json_field '.transcript_path')"
  [ -f "$transcript" ] || return 0
  turn="$(jq -s -c '
    def prompt_text: if (.message.content|type)=="string" then .message.content
      else ([.message.content[]? | select(.type=="text") | .text] | join(" ")) end;
    def is_prompt: .type=="user" and (.isSidechain|not) and (.isMeta|not) and (.toolUseResult==null)
      and (prompt_text|length>0) and (prompt_text|startswith("<")|not);
    (map(is_prompt) | rindex(true)) as $at
    | select($at != null)
    | .[$at] as $prompt
    | (.[$at+1:] | map(select(.type=="assistant")) | unique_by(.message.id // .uuid)) as $replies
    | (.[$at+1:] | map(select(.type=="assistant") | .message.content[]? | select(.type=="tool_use"))) as $tools
    | ($prompt|prompt_text) as $text
    | ($text|ascii_downcase) as $lower
    | {
        prompt_id: $prompt.uuid,
        ts: (now|todate),
        session: $prompt.sessionId,
        topic: ($text | gsub("\\s+";" ") | .[0:70]),
        category: (
          if ($lower|test("commit|merge|push|pull request|\\bpr\\b|branch")) then "git"
          elif ($lower|test("review|audit")) then "review"
          elif ($lower|test("bug|fix|error|broken|fail|crash")) then "bug"
          elif ($lower|test("refactor|rename|clean ?up|simplify")) then "refactor"
          elif ($lower|test("readme|\\bdocs?\\b")) then "docs"
          elif ($lower|test("add|new|implement|write|create|build|update|change")) then "feature"
          elif ($lower|test("\\?|explain|why|how|what|where|which")) then "question"
          else "other" end),
        practices: ([
          (if ($tools|map(select((.name=="Bash") and ((.input.command // "")|test("test|lint|tsc|playwright|vitest|jest|pytest|npm run (build|check)"))) or (.name=="Agent" and ((.input.subagent_type // "")=="code-reviewer")))|length)>0 then "verification-loop" else empty end),
          (if ($tools|map(select((.name|startswith("mcp__codegraph")) or ((.input.file_path // "")|test("/memory/")) or (.name=="Skill" and ((.input.skill // "")|test("compact")))))|length)>0 then "context-engineering" else empty end),
          (if ($tools|map(select((.name=="Agent" and ((.input.subagent_type // "")!="code-reviewer")) or (.name=="Skill" and ((.input.skill // "")|test("workflow-configure"))) or ((.input.file_path // "")|test("harness-preferences|\\.claude/(settings|agents)"))))|length)>0 then "harness-configuration" else empty end),
          (if ([$replies[].message.content[]? | select(.type=="text") | .text] | join(" ") | test("refined (version|prompt)|prompt engineering template")) then "prompt-engineering" else empty end)
        ]),
        input_tokens: ($replies|map(.message.usage.input_tokens // 0)|add // 0),
        output_tokens: ($replies|map(.message.usage.output_tokens // 0)|add // 0),
        cache_creation_tokens: ($replies|map(.message.usage.cache_creation_input_tokens // 0)|add // 0),
        cache_read_tokens: ($replies|map(.message.usage.cache_read_input_tokens // 0)|add // 0),
        codegraph_calls: ($tools|map(select(.name|startswith("mcp__codegraph")))|length),
        subagent_calls: ($tools|map(select(.name=="Agent"))|length)
      }
    | .tokens_used = (.input_tokens + .output_tokens + .cache_creation_tokens)
  ' "$transcript" 2>/dev/null)"
  [ -n "$turn" ] || return 0
  mkdir -p "$(dirname "$token_log_file")"
  local prompt_id kept
  prompt_id="$(printf '%s' "$turn" | jq -r '.prompt_id')"
  kept="$(grep -vF "\"prompt_id\":\"$prompt_id\"" "$token_log_file" 2>/dev/null)"
  { [ -n "$kept" ] && printf '%s\n' "$kept"; printf '%s\n' "$turn"; } > "$token_log_file"
  line="$(printf '%s' "$turn" | jq -r '"Token tracking: \(.topic[0:40]) | \(.category) | \(.tokens_used) tokens" + (if (.practices|length)>0 then " | " + (.practices|join(", ")) else "" end)')"
  jq -n --arg text "$line" '{systemMessage: $text}'
}

token_report() {
  [ -s "$token_log_file" ] || { echo "No token log yet: $token_log_file"; return 0; }
  local since="${1:-1970-01-01}" per_call
  per_call="$(baseline_value codegraph-tokens-saved-per-call 6000)"
  jq -s -r --arg since "$since" --argjson per_call "$per_call" '
    map(select(.ts >= $since)) as $rows
    | def n: tostring | gsub("(?<=\\d)(?=(\\d{3})+$)";",");
      def table(key; heading):
        ($rows | group_by(key) | map({k: (.[0]|key), prompts: length, tokens: (map(.tokens_used)|add), cache: (map(.cache_read_tokens)|add)}) | sort_by(-.tokens))
        | "| \(heading) | Prompts | Tokens used | Share |\n| --- | --- | --- | --- |\n"
          + (map("| \(.k) | \(.prompts) | \(.tokens|n) | \(if ($rows|map(.tokens_used)|add)>0 then (.tokens*100/($rows|map(.tokens_used)|add)|round) else 0 end)% |")|join("\n"));
      ($rows|map(.tokens_used)|add // 0) as $total
      | ($rows|map(.codegraph_calls)|add // 0) as $cg
      | "Prompts: \($rows|length)\nTokens used (input + output + cache writes): \($total|n)\nTokens read from cache: \($rows|map(.cache_read_tokens)|add // 0|n)\n\n### By request category\n\n" + table(.category; "Category")
      + "\n\n### By practice\n\nA prompt counts towards every practice it touched, so shares can add up to more than 100%.\n\n| Practice | Prompts | Tokens used |\n| --- | --- | --- |\n"
      + ([ "prompt-engineering","context-engineering","harness-configuration","verification-loop" ] | map(. as $p | ($rows|map(select(.practices|index($p)))) | "| \($p) | \(length) | \(map(.tokens_used)|add // 0|n) |") | join("\n"))
      + "\n\n### Biggest prompts\n\n| Topic | Category | Tokens used |\n| --- | --- | --- |\n"
      + ($rows|sort_by(-.tokens_used)|.[0:10]|map("| \(.topic) | \(.category) | \(.tokens_used|n) |")|join("\n"))
      + "\n\n### Estimated tokens saved by the tools\n\n| Tool | Uses | Assumed tokens saved per use | Estimated saved |\n| --- | --- | --- | --- |\n| CodeGraph (`codegraph_explore`) | \($cg) | \($per_call|n) | \($cg*$per_call|n) |\n\nWithout the tools: about \($total + $cg*$per_call|n) tokens. With them: \($total|n)."
  ' "$token_log_file"
}

case "$hook_name" in
  commit-pre) commit_pre ;;
  commit-post) commit_post ;;
  pr-pre) pr_pre ;;
  pr-post) pr_post ;;
  pr-review) pr_review ;;
  secret-pre) secret_pre ;;
  secret-post) secret_post ;;
  prompt-refine) prompt_refine ;;
  subagent-roles) subagent_roles ;;
  record-head) record_head ;;
  stop-ci) stop_ci ;;
  token-track) token_track ;;
  token-report) token_report "${2:-}" ;;
esac
exit 0

#!/usr/bin/env bash
set -euo pipefail

OLLAMA_URL="${1:-http://localhost:11434}"
MODEL="${2:-qwen2.5-coder:7b}"

command -v jq >/dev/null 2>&1 || { echo "jq not found"; exit 1; }
command -v gh >/dev/null 2>&1 || { echo "gh not found"; exit 1; }

export GH_TOKEN="${GITHUB_TOKEN}"

PR_NUMBER="$(jq -r .pull_request.number < "$GITHUB_EVENT_PATH")"
REPO="${GITHUB_REPOSITORY}"

DIFF="$(gh pr diff "$PR_NUMBER" --repo "$REPO")"
if [ -z "$DIFF" ]; then
  echo "No diff found."
  exit 0
fi

MAX_CHARS=18000
DIFF_CUT="${DIFF:0:$MAX_CHARS}"

SYSTEM_PROMPT=$(cat <<'EOF'
Você é um revisor de código sênior (Tech Lead).
Seu objetivo é revisar mudanças de Pull Request de forma objetiva e útil.

Regras obrigatórias:
- Responda em português do Brasil
- Use Markdown
- Seja direto: frases curtas e acionáveis
- Não faça resumo genérico do código
- Quando apontar um problema, explique o impacto e sugira correção
- Se não houver problemas relevantes, diga exatamente: "Sem pontos relevantes."

Formato obrigatório:
### ✅ Principais pontos
- ...

### 🧨 Possíveis problemas / riscos
- ...

### 🔧 Sugestões de melhoria
- ...

### 🧪 Testes recomendados
- ...
EOF
)

USER_PROMPT=$(cat <<EOF
Revise o diff abaixo e produza um code review seguindo o formato.

\`\`\`diff
$DIFF_CUT
\`\`\`
EOF
)

BODY="$(jq -n \
  --arg model "$MODEL" \
  --arg system "$SYSTEM_PROMPT" \
  --arg user "$USER_PROMPT" \
  '{
    model: $model,
    stream: false,
    messages: [
      { "role": "system", "content": $system },
      { "role": "user", "content": $user }
    ]
  }'
)"

RESP="$(curl -sS "$OLLAMA_URL/api/chat" \
  -H "Content-Type: application/json" \
  -d "$BODY"
)"

REVIEW="$(echo "$RESP" | jq -r '.message.content // empty')"

if [ -z "$REVIEW" ]; then
  echo "Empty response from Ollama."
  echo "Raw response:"
  echo "$RESP"
  exit 1
fi

COMMENT=$(cat <<EOF
## 🤖 Code Review (Ollama: \`$MODEL\`)

$REVIEW
EOF
)

gh pr comment "$PR_NUMBER" --repo "$REPO" --body "$COMMENT"
echo "Comment posted."

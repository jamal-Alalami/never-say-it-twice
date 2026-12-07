# nsit secret scrubber: one implementation, used for every string that is
# persisted (entries, history, rendered rules, the CLAUDE.md block, session
# state, logs) and by `nsit audit`.
# Its patterns are a superset of the repo's ./check secret scan.

# [kind, regex] pairs. Order matters: specific formats first, generic last.
def _nsit_secret_patterns: [
  ["private-key", "-----BEGIN [A-Z ]*PRIVATE KEY-----[\\s\\S]*?(-----END [A-Z ]*PRIVATE KEY-----|$)"],
  ["api-key", "sk-(ant-)?[A-Za-z0-9_-]{20,}"],
  ["github-token", "(ghp|gho|ghs|ghu|ghr)_[A-Za-z0-9]{30,}"],
  ["github-token", "github_pat_[A-Za-z0-9_]{30,}"],
  ["npm-token", "npm_[A-Za-z0-9]{30,}"],
  ["aws-key", "AKIA[0-9A-Z]{16}"],
  ["slack-token", "xox[abprs]-[A-Za-z0-9-]{10,}"],
  ["url-credentials", "[a-z][a-z0-9+.-]*://[^/\\s:@]+:[^/\\s@]+@"],
  ["bearer-token", "[Bb]earer\\s+[A-Za-z0-9._~+/-]{20,}"],
  ["jwt", "eyJ[A-Za-z0-9_-]{5,}\\.eyJ[A-Za-z0-9_-]{5,}\\.[A-Za-z0-9_-]*"],
  ["json-secret", "(?i)\"[a-z0-9_]*(token|secret|password|passwd|api_?key|access_?key|private_?key|credential)[a-z0-9_]*\"\\s*:\\s*\"[^\"]{6,}\""],
  ["assignment", "(?i)\\b[a-z0-9_]*(token|secret|password|passwd|pwd|api_?key|access_?key|private_?key|credential)[a-z0-9_]*\\s*[=:]\\s*['\"]?[^\\s'\",;]{6,}['\"]?"]
];

# A run of 20+ token characters mixing lower case, upper case and digits,
# with no "/" or "." (which spares paths and file names). A code
# identifier made of a few long word and number runs (parseISO8601Timestamp:
# parse, ISO, 8601, Timestamp) is spared: random tokens break into many
# short runs, at least one per 5 characters.
def _nsit_identifier:
  test("^[A-Za-z0-9_]+$")
  and ([scan("[A-Z]?[a-z]+|[A-Z]+(?![a-z])|[0-9]+")] | length) * 5 <= length;
def _nsit_high_entropy:
  gsub("(?<t>[A-Za-z0-9_+=-]{20,})";
       if (.t | test("[a-z]")) and (.t | test("[A-Z]")) and (.t | test("[0-9]")) and (.t | _nsit_identifier | not)
       then "[redacted:high-entropy]" else .t end);

# scrub($envvals): the string with every secret replaced by
# [redacted:<kind>]. $envvals is an array of literal values from the
# project's .env files, matched literally (not as regexes).
def scrub($envvals):
  reduce ($envvals[] | select(type == "string" and length >= 6)) as $v
    (.; split($v) | join("[redacted:env-value]"))
  | reduce _nsit_secret_patterns[] as $p
    (.; gsub($p[1]; "[redacted:" + $p[0] + "]"))
  | _nsit_high_entropy;

def has_secret($envvals): scrub($envvals) != .;

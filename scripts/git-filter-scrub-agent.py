"""Git history cleanup: map agent authors and strip Co-authored-by trailers.

One-time (already applied on 2026-11-30):

  git filter-repo --force --use-mailmap --mailmap .mailmap \\
    --replace-message scripts/history-scrub-agent-messages.txt
  git filter-repo --force --replace-message scripts/history-scrub-agent-messages.txt

See docs/SECURITY.md.
"""
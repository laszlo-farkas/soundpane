# Used by git-filter-repo --commit-callback (not imported by the app).
def commit_callback(commit, metadata):
    name = b"Laszlo Farkas"
    email = b"ymfhtc@gmail.com"
    rewrite_emails = {
        b"cursoragent@cursor.com",
        b"ymf@Laszlos-MacBook-Air.local",
    }
    if commit.author_email in rewrite_emails:
        commit.author_name = name
        commit.author_email = email
    if commit.committer_email in rewrite_emails:
        commit.committer_name = name
        commit.committer_email = email
    lines = commit.message.split(b"\n")
    kept = [
        line
        for line in lines
        if not line.strip().lower().startswith(b"co-authored-by:")
    ]
    commit.message = b"\n".join(kept).rstrip() + b"\n"
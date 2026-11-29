# entourage asks every repo for a `setup` recipe that makes a fresh checkout
# ready to work in ("What a repo provides" in herdr/README.md). This repo has
# nothing to install: its tests need only bash and the machine's own git,
# sqlite3 and jq. So setup writes nothing, which also makes it safe to run
# twice. Anything a new worktree comes to need goes here.
setup:
    @echo "entourage: nothing to install"

# What `task finish` may throw away with a worktree. Setup makes nothing, but
# `herdr-app check`, run after each mod edit, writes these into each mod folder
# it checks, and writes them again for each Herdr version. They are the
# patterns of herdr/.gitignore, from the repo's root, and must stay the same:
# a test in test/task.sh fails when one there is missing here. The quotes keep
# sh from expanding the `*` against the mod folders.
made-by-setup:
    @echo "herdr/mods/*/jsconfig.json"
    @echo "herdr/mods/*/*.d.ts"

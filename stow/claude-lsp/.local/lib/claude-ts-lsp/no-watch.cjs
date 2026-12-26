// tsserver walks every folder it watches. In a repo with many git worktrees inside it that never
// finishes, and it answers "1 reference" for everything. This flag leaves the watching to the client.
if (/tsserver\.js$/.test(process.argv[1] || "") && !process.argv.includes("--canUseWatchEvents")) {
  process.argv.push("--canUseWatchEvents");
}

# On the Mac, by itself: waits for the build, keeps it, then the whole suite on the same commit.
for i in $(seq 200); do grep -q "dmg exit" ~/od/dmg.log && break; sleep 3; done
tail -1 ~/od/dmg.log; cp ~/od/claude-phase-3b/dist/Open-Dive-0.3.0.dmg ~/od/kept/; shasum -a 256 ~/od/kept/Open-Dive-0.3.0.dmg; cat ~/od/claude-phase-3b/BUILT_FROM
cd ~/od/claude-phase-3b && rm -f test.log stacks.txt app.png; ./scripts/mac-tests.sh .
echo "chain: exit $?"

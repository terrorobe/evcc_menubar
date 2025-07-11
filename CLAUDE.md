# Instructions for Claude

## Building and Installing EVCCMenuBar

After making any source code changes and before asking the user to test:

1. Build the app:
   ```bash
   ./build_app.sh
   ```

2. Copy to Applications:
   ```bash
   cp -R EVCCMenuBar.app /Applications/
   ```

3. If the app is currently running, remind the user to quit and restart it to see the changes.

## Important Notes

- The app must be rebuilt after ANY source code changes
- The build script creates `EVCCMenuBar.app` in the current directory
- Always verify the build succeeded before asking the user to test
- The installed app location is `/Applications/EVCCMenuBar.app`
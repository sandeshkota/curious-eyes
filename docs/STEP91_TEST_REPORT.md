# Step 91 verification

Validated against the available Step 90 project baseline on Linux with Godot 4.8, Python 3.12, Pillow and Node.

| Test | Result |
| --- | --- |
| Full Python editor suite | 95 passed, 0 failed |
| Step 91 publishing integration (included above; final rerun) | 17 passed, 0 failed |
| Full JavaScript editor suite | 60 passed, 0 failed |
| Step 91 DOM/API-wiring tests (included above) | 2 passed, 0 failed |
| Step 90 Python content packager | 9 passed, 0 failed |
| Godot downloadable-content regression | 38 assertions passed, 0 failed |
| Editor export exclusions | Verified |
| New Python and JavaScript syntax | Verified |

## New coverage
- Connect only a separate checkout with the expected origin and branch.
- Prepare a release without mutating the checkout or remote.
- Real Godot-validated downloadable content package committed and pushed to a temporary local bare Git repository.
- Changes, same-revision reuse, unpublishing and forward-commit rollback with old archives retained.
- Reject stale source, artwork, registry, draft hashes, dirty checkout, remote divergence, unknown historical commit and symlink paths.
- Maintain at least one enabled bundled starter level.
- Recover a failed push by sending precisely the pending commit.
- HTTP publishing routes, cross-origin rejection and static JS route.
- UI control state, review token, confirmation, pending retry and rollback wiring through simulated DOM/API.

No real GitHub credentials, repo mutation, signed APK, remote Pages deployment or live Android/device test was used. No browser executable was available for rendered visual QA; the user should open the editor and manually smoke-test the Publishing tab. The full 43-suite Godot regression was not rerun because no runtime source was changed; the relevant 38-assertion content suite was rerun.

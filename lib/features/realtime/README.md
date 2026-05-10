# Realtime Module Notes

This document tracks focused fixes applied to realtime rendering and navigation wiring, without changing recognition or websocket processing logic.

## Applied fixes

- Bottom bar visibility:
  - App startup now goes through `AppShell` (instead of opening realtime screen directly), so the bottom navigation bar is visible and updates in realtime mode like other tabs.
- Camera display flip:
  - Horizontal flip is applied only in the preview rendering widget (`_MirroredCameraPreview`), with no change to camera frame processing/sending.
- Skeleton orientation:
  - Skeleton overlay rendering is rotated 90 degrees clockwise at UI paint level (`Transform.rotate` around the canvas center).
- Cleanup:
  - Removed duplicate/redundant realtime imports and did minor structural cleanup for readability.

## Scope safety

- No backend/API logic was changed.
- No websocket protocol logic was changed.
- No sign recognition data flow or algorithm behavior was changed.
- Non-realtime features (`courses`, `admin`, `development`, `info`, `system`, `translation`, `videos`) were not modified.

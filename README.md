# docking_station

The docking station lets the outside world into trajectories: it reads
events from the logbook in order and decides, for each one, whether it comes
in and where it goes.

This repo is a pub workspace of two packages:

- [`packages/service`](packages/service/README.md):
  `is_docking_station_service`, the docking station itself. Never
  published; built in infra from a `is_docking_station_service-vX.Y.Z` tag.
- [`packages/entries`](packages/entries/README.md):
  `is_docking_station_entries`, the logbook entries the service writes,
  published to pub.dev and tagged `is_docking_station_entries-vX.Y.Z`.

One `pubspec.lock` at the root resolves both, so the service always builds
against `packages/entries` at the same commit. A service version is tagged
only on a commit whose `packages/entries` version is already on pub.dev with
the same contents, since every other reader takes the entries package from
there. The `service tag` workflow checks it on every service tag, and
`dart run packages/service/tool/check_entries_are_published.dart` checks it
before one; a tag that fails is not deployed.

Design notes are in [`doc/`](doc/).

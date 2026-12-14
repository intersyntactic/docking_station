# docking_station

The docking station lets the outside world into trajectories: it reads
events from the logbook in order and decides, for each one, whether it comes
in and where it goes.

This repo is a pub workspace of two packages:

- [`packages/service`](packages/service/README.md):
  `is_docking_station_service`, the docking station itself. Never
  published; built in infra from a `is_docking_station_service-vX.Y.Z` tag.
- [`packages/format`](packages/format/README.md):
  `is_docking_station_format`, the format of the entries the service writes,
  published to pub.dev and tagged `is_docking_station_format-vX.Y.Z`.

One `pubspec.lock` at the root resolves both, so the service always builds
against `packages/format` at the same commit. A service version is tagged
only on a commit whose `packages/format` version is already on pub.dev with
the same contents, since every other reader takes the format from there.

Design notes are in [`doc/`](doc/).

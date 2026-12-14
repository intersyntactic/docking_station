/// A new version of the rules table; see [runWriteRulesVersionCommand].
library;

import 'dart:io';

import 'package:is_docking_station_service/is_docking_station_service.dart';

Future<void> main(List<String> arguments) async =>
    exit(await runWriteRulesVersionCommand(arguments));

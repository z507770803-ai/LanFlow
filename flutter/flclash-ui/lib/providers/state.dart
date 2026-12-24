import 'dart:async';
import 'dart:collection';

import 'package:collection/collection.dart';
import 'package:lan_flow/common/common.dart';
import 'package:lan_flow/common/mitm_module_file.dart';
import 'package:lan_flow/core/core.dart';
import 'package:lan_flow/database/database.dart';
import 'package:lan_flow/enum/enum.dart';
import 'package:lan_flow/models/custom_profile_issues.dart';
import 'package:lan_flow/models/custom_proxy_names.dart';
import 'package:lan_flow/models/models.dart';
import 'package:lan_flow/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:freezed_annotation/freezed_annotation.dart'
    show EqualUnmodifiableListView;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'app.dart';
import 'config.dart';
import 'core.dart';
import 'database.dart';
import 'mitm.dart';
import 'tailnet.dart';

part 'generated/state.g.dart';
part 'state/proxies.dart';
part 'state/navigation.dart';
part 'state/system.dart';
part 'state/theme.dart';
part 'state/profile.dart';
part 'state/custom.dart';

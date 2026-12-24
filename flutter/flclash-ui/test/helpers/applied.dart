import 'package:lan_flow/common/recipe.dart';
import 'package:lan_flow/models/models.dart';
import 'package:lan_flow/state.dart';

const ApplyKey appliedKey = (
  digest: 'd',
  recipe: Recipe(source: 'profile.yaml'),
  tailscaleInbound: TailscaleInbound(),
  host: <String, Object?>{},
  options: CoreOptions(testUrl: 'https://a.test'),
);

import '../api/core_api.dart';
import '../api/dto.dart';

/// Concord 核才有的能力，在三核后端上抛 [UnsupportedError]。
///
/// MITM、Tailscale、规则集、share-link 编解码、age 解密、解锁检测
/// 都是 Concord 的实现，不是三核协议的一部分。调用方按
/// [CoreController] 选的后端区分，不会在多核后端上调它们。
/// 从 [BaseMultiCoreApi] 里抽出来，只为把基类压回 800 行以内。
mixin ConcordOnlyApi implements CoreApi {
  @override
  Future<MeshStatus> tailnetStatus() =>
      throw UnsupportedError('Tailscale is Concord-only');

  @override
  Stream<MeshStatus> watchTailnet() =>
      throw UnsupportedError('Tailscale is Concord-only');

  @override
  Future<void> logoutTailnet() =>
      throw UnsupportedError('Tailscale is Concord-only');

  @override
  Future<void> loginTailnet() =>
      throw UnsupportedError('Tailscale is Concord-only');

  @override
  Future<MeshPingResult> pingPeer(String addr, {required Duration timeout}) =>
      throw UnsupportedError('Tailscale is Concord-only');

  @override
  Future<TextOutput> decryptConfig(
    String profilePath,
    String key, {
    String? outputFile,
  }) => throw UnsupportedError('age-encrypted configs are Concord-only');

  @override
  Future<List<String>> encodeLinks(List<JsonMap> proxies) =>
      throw UnsupportedError(
        'share-link codec is Concord-only; Dart-side codec is a follow-up',
      );

  @override
  Future<List<List<JsonMap>>> decodeLinks(List<String> lines) =>
      throw UnsupportedError(
        'share-link codec is Concord-only; Dart-side codec is a follow-up',
      );

  @override
  Future<TextOutput> dumpRuleSet(String profilePath, {String? outputFile}) =>
      throw UnsupportedError('rule sets are Concord-only');

  @override
  Future<Object?> ruleList() =>
      throw UnsupportedError('rule sets are Concord-only');

  @override
  Future<RuleSetInfoDto> inspectRuleSet(String name, {String? url}) =>
      throw UnsupportedError('rule sets are Concord-only');

  @override
  Future<List<ServiceItem>> checkServices(
    String proxy,
    List<String> names, {
    required int timeout,
    Duration? guard,
  }) => throw UnsupportedError('service checks are Concord-only');

  @override
  Future<JsonMap?> mitmCertificate() =>
      throw UnsupportedError('MITM is Concord-only');

  @override
  Future<JsonMap> generateMitmCertificate() =>
      throw UnsupportedError('MITM is Concord-only');

  @override
  Future<JsonMap> validateMitm(JsonMap config) =>
      throw UnsupportedError('MITM is Concord-only');

  @override
  Future<String> issueMitmCertificate(String host) =>
      throw UnsupportedError('MITM is Concord-only');

  @override
  Future<Object?> runMitmScript(String name, {Duration? guard}) =>
      throw UnsupportedError('MITM is Concord-only');

  @override
  Future<Object?> mitmExchanges(int connectionId) =>
      throw UnsupportedError('MITM is Concord-only');

  @override
  Future<MitmQueryAnswer> mitmQuery({
    MitmFilter filter = const MitmFilter(),
    int? before,
    int? limit,
    int? since,
    bool facets = false,
    int? rateFrom,
  }) => throw UnsupportedError('MITM is Concord-only');

  @override
  Future<Object?> mitmExchange(int id) =>
      throw UnsupportedError('MITM is Concord-only');

  @override
  Future<Object?> mitmBody(int id, {required bool response}) =>
      throw UnsupportedError('MITM is Concord-only');

  @override
  Future<T> readMitmModule<T>(
    String text, {
    Map<String, String> arguments = const {},
    Map<String, String> attachments = const {},
    String language = '',
    required T Function(JsonMap answer) read,
  }) => throw UnsupportedError('MITM is Concord-only');

  @override
  Future<JsonMap> mitmModuleStatus() =>
      throw UnsupportedError('MITM is Concord-only');

  @override
  Future<void> fetchMitmModule({String? name}) =>
      throw UnsupportedError('MITM is Concord-only');
}

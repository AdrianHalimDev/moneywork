import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

import 'web_update_stub.dart'
    if (dart.library.js_interop) 'web_update_browser.dart' as browser;

@immutable
class WebBuild {
  const WebBuild(this.version, this.number, {this.deployment});

  final String version;
  final int number;
  final String? deployment;

  String get label => '$version+$number';

  bool supersedes(WebBuild running) =>
      number > running.number ||
      (number == running.number &&
          deployment != null &&
          running.deployment != null &&
          deployment != running.deployment);

  static WebBuild? fromJson(Map<String, dynamic> data) {
    final number = int.tryParse(data['build_number']?.toString() ?? '');
    final version = data['version'];
    if (number == null || number < 1 || version is! String || version.isEmpty) {
      return null;
    }
    final deployment = data['deployment'];
    return WebBuild(version, number,
        deployment:
            deployment is String && deployment.isNotEmpty ? deployment : null);
  }
}

class WebUpdateService {
  WebUpdateService._();
  static final instance = WebUpdateService._();
  Future<WebBuild?>? _running;

  /// Prefer the compiled production marker. Direct local builds take one
  /// startup snapshot so later checks can compare against a stable version.
  Future<WebBuild?> get running => _running ??= _loadRunning();

  Future<WebBuild?> _loadRunning() async {
    if (!kIsWeb) return null;
    const version = String.fromEnvironment('MONEYWORK_WEB_VERSION');
    const build = int.fromEnvironment('MONEYWORK_WEB_BUILD');
    const deployment = String.fromEnvironment('MONEYWORK_WEB_DEPLOYMENT');
    if (version.isNotEmpty && build > 0) {
      return WebBuild(version, build,
          deployment: deployment.isEmpty ? null : deployment);
    }
    try {
      final info =
          await PackageInfo.fromPlatform().timeout(const Duration(seconds: 8));
      return WebBuild.fromJson({
        'version': info.version,
        'build_number': info.buildNumber,
      });
    } catch (_) {
      return null;
    }
  }

  Future<WebBuild?> check() async {
    final installed = await running;
    if (installed == null) throw const FormatException('Missing web version');
    final uri =
        browser.baseUri.resolve('version.json').replace(queryParameters: {
      'check': DateTime.now().millisecondsSinceEpoch.toString(),
    });
    final response = await http.get(uri, headers: {
      'Cache-Control': 'no-cache'
    }).timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) {
      throw const FormatException('Unable to read the deployed web version');
    }
    final data = jsonDecode(response.body);
    final current =
        data is Map<String, dynamic> ? WebBuild.fromJson(data) : null;
    if (current == null) throw const FormatException('Invalid web version');
    return current.supersedes(installed) ? current : null;
  }

  void reload() => browser.reloadPage();
}

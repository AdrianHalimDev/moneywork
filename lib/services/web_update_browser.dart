import 'dart:js_interop';

@JS('document.baseURI')
external String get _baseUri;

@JS('window.location.reload')
external void _reload();

Uri get baseUri => Uri.parse(_baseUri);

void reloadPage() => _reload();

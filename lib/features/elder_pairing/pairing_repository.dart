import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/network/api_exception.dart';
import '../../core/providers/core_providers.dart';
import '../auth/domain/auth_result_model.dart';

final pairingRepositoryProvider = Provider<PairingRepository>(
    (ref) => ApiPairingRepository(ref.watch(apiClientProvider)));
final pairingClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

const pairingLoginPath = '/pairing';
const pairingRedeemEndpoint = '/elder-pairings/redeem';

final _qrLink = RegExp(r'^agecare://pair\?c=([A-Za-z0-9_-]{43})$');
final _qrSecret = RegExp(r'^[A-Za-z0-9_-]{43}$');
final _numericCode = RegExp(r'^[0-9]{12}$');

String? readPairingQr(String input) {
  final match = _qrLink.firstMatch(input);
  return match?.end == input.length ? match?.group(1) : null;
}

bool isPairingNumericCode(String input) =>
    input.length == 12 && _numericCode.hasMatch(input);

final _deviceLink = RegExp(r'^agecare://elder-join\?c=([A-Za-z0-9_-]{43})$');

String? readDeviceQr(String input) {
  final match = _deviceLink.firstMatch(input);
  return match?.end == input.length ? match?.group(1) : null;
}

class DeviceGrant {
  const DeviceGrant(this.link, this.shortCode, this.pollToken, this.expiresAt);
  final String link;
  final String shortCode;
  final String pollToken;
  final DateTime expiresAt;

  factory DeviceGrant.fromJson(Map<String, dynamic> data) {
    final link = data['qr_link'] as String;
    final short = data['short_code'] as String;
    final token = data['poll_token'] as String;
    if (readDeviceQr(link) == null ||
        readDeviceQr(link) == token ||
        !isPairingNumericCode(short) ||
        token.length != 43 ||
        !_qrSecret.hasMatch(token)) {
      throw const FormatException('Respuesta de vinculación inválida.');
    }
    return DeviceGrant(link, short, token, _date(data['expires_at'])!);
  }
}

enum DeviceStatus { pending, expired, consumed, claimed }

typedef DevicePoll = ({DeviceStatus status, AuthResultModel? session});

enum PairingStatus { none, pending, expired, redeemed }

class PairingCurrent {
  const PairingCurrent(this.status, {this.expiresAt, this.redeemedAt});

  factory PairingCurrent.fromJson(Map<String, dynamic> json) => PairingCurrent(
        PairingStatus.values.byName(json['status'] as String),
        expiresAt: _date(json['expires_at']),
        redeemedAt: _date(json['redeemed_at']),
      );

  final PairingStatus status;
  final DateTime? expiresAt;
  final DateTime? redeemedAt;
}

class PairingIssued {
  const PairingIssued(this.id, this.link, this.shortCode, this.expiresAt);

  factory PairingIssued.fromJson(Map<String, dynamic> json) {
    final link = json['link'];
    final code = json['short_code'];
    if (link is! String ||
        code is! String ||
        readPairingQr(link) == null ||
        !isPairingNumericCode(code)) {
      throw const FormatException('Respuesta de vinculación inválida.');
    }
    return PairingIssued(
      json['pairing_id'] as String,
      link,
      code,
      _date(json['expires_at'])!,
    );
  }

  final String id;
  final String link;
  final String shortCode;
  final DateTime expiresAt;

  String get groupedCode =>
      List.generate(3, (index) => shortCode.substring(index * 4, index * 4 + 4))
          .join(' ');
}

DateTime? _date(Object? value) =>
    value == null ? null : DateTime.parse(value as String).toUtc();

abstract interface class PairingRepository {
  Future<DeviceGrant> startDevice(CancelToken cancel);
  Future<DevicePoll> pollDevice(String token, CancelToken cancel);
  Future<void> claimDevice(String patientId, String code, CancelToken cancel);
  Future<PairingIssued> create(String patientId, CancelToken cancel);
  Future<PairingCurrent> current(String patientId, CancelToken cancel);
  Future<bool> hasElder(String patientId, CancelToken cancel);
  Future<void> cancel(String patientId, CancelToken cancel);
  Future<void> removeElder(String patientId, CancelToken cancel);
  Future<AuthResultModel> redeem(String code, CancelToken cancel);
}

class ApiPairingRepository implements PairingRepository {
  ApiPairingRepository(this._api);
  final ApiClient _api;

  String _patient(String id) => '/patients/${Uri.encodeComponent(id)}';
  String _pairings(String id) => '${_patient(id)}/elder-pairings';

  @override
  Future<DeviceGrant> startDevice(CancelToken cancel) => guardApiCall(() async {
        final response = await _api.dio.post<Map<String, dynamic>>(
            '/elder-pairings/device',
            cancelToken: cancel,
            options: Options(followRedirects: false));
        return DeviceGrant.fromJson(response.data!);
      });

  @override
  Future<DevicePoll> pollDevice(String token, CancelToken cancel) =>
      guardApiCall(() async {
        final response = await _api.dio.post<Map<String, dynamic>>(
            '/elder-pairings/device/poll',
            data: {'poll_token': token},
            cancelToken: cancel,
            options: Options(followRedirects: false));
        final data = response.data!;
        final status = DeviceStatus.values.byName(data['status'] as String);
        return (
          status: status,
          session: status == DeviceStatus.claimed
              ? AuthResultModel.fromJson(data)
              : null
        );
      });

  @override
  Future<void> claimDevice(String patientId, String code, CancelToken cancel) =>
      guardApiCall(() async {
        await _api.dio.post('${_pairings(patientId)}/claim',
            data: {'claim_code': code},
            cancelToken: cancel,
            options: Options(followRedirects: false));
      });

  @override
  Future<PairingIssued> create(String patientId, CancelToken cancel) =>
      guardApiCall(() async {
        final response = await _api.dio.post<Map<String, dynamic>>(
            _pairings(patientId),
            cancelToken: cancel,
            options: Options(followRedirects: false));
        return PairingIssued.fromJson(response.data!);
      });

  @override
  Future<PairingCurrent> current(String patientId, CancelToken cancel) =>
      guardApiCall(() async {
        final response = await _api.dio.get<Map<String, dynamic>>(
            '${_pairings(patientId)}/current',
            cancelToken: cancel);
        return PairingCurrent.fromJson(response.data!);
      });

  @override
  Future<bool> hasElder(String patientId, CancelToken cancel) =>
      guardApiCall(() async {
        final response = await _api.dio.get<Map<String, dynamic>>(
            '${_patient(patientId)}/members',
            cancelToken: cancel);
        return (response.data!['items'] as List).any((member) =>
            member is Map &&
            member['role'] == 'elder' &&
            member['is_owner'] == false);
      });

  @override
  Future<void> cancel(String patientId, CancelToken cancel) =>
      guardApiCall(() async {
        await _api.dio
            .delete('${_pairings(patientId)}/current', cancelToken: cancel);
      });

  @override
  Future<void> removeElder(String patientId, CancelToken cancel) =>
      guardApiCall(() async {
        await _api.dio.delete('${_patient(patientId)}/members/elder',
            cancelToken: cancel);
      });

  @override
  Future<AuthResultModel> redeem(String code, CancelToken cancel) =>
      guardApiCall(() async {
        if (!isPairingNumericCode(code) &&
            !(code.length == 43 && _qrSecret.hasMatch(code))) {
          throw const FormatException('Formato de código inválido.');
        }
        final response = await _api.dio.post<Map<String, dynamic>>(
            pairingRedeemEndpoint,
            data: {'code': code},
            cancelToken: cancel,
            options: Options(followRedirects: false));
        return AuthResultModel.fromJson(response.data!);
      });
}

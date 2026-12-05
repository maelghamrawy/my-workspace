import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_workspace/features/shopping/data/shopping_repository_impl.dart';

class MockDio extends Mock implements Dio {}

Response<Map<String, dynamic>> _ok(Map<String, dynamic> data) =>
    Response<Map<String, dynamic>>(
      requestOptions: RequestOptions(path: ''),
      statusCode: 200,
      data: data,
    );

const _workspaceJson = {
  'id': 'ws-1',
  'name': 'Groceries',
  'type': 'recurring',
  'renewal_day': 15,
  'budget_amount': '500.00',
  'spent_amount': '0.00',
  'remaining_budget': '500.00',
  'invite_code': 'ABC12345',
  'billing_cycle': '2026-12',
  'pending_count': 0,
  'purchased_count': 0,
  'alert_label': "I'm at the supermarket",
};

void main() {
  late MockDio dio;
  late ShoppingRepositoryImpl repo;

  setUp(() {
    dio = MockDio();
    repo = ShoppingRepositoryImpl(dio: dio);
  });

  test('updateWorkspace omits alert_label unless setAlertLabel is true',
      () async {
    when(
      () => dio.patch<Map<String, dynamic>>(
        any(),
        data: any(named: 'data'),
      ),
    ).thenAnswer((_) async => _ok(_workspaceJson));

    await repo.updateWorkspace(id: 'ws-1', name: 'Renamed');
    final omitted = verify(
      () => dio.patch<Map<String, dynamic>>(
        '/workspaces/ws-1',
        data: captureAny(named: 'data'),
      ),
    ).captured.single as Map<String, dynamic>;
    expect(omitted.containsKey('alert_label'), isFalse);
    expect(omitted['name'], 'Renamed');

    await repo.updateWorkspace(
      id: 'ws-1',
      alertLabel: "I'm at the airport",
      setAlertLabel: true,
    );
    final set = verify(
      () => dio.patch<Map<String, dynamic>>(
        '/workspaces/ws-1',
        data: captureAny(named: 'data'),
      ),
    ).captured.last as Map<String, dynamic>;
    expect(set['alert_label'], "I'm at the airport");

    await repo.updateWorkspace(
      id: 'ws-1',
      alertLabel: null,
      setAlertLabel: true,
    );
    final cleared = verify(
      () => dio.patch<Map<String, dynamic>>(
        '/workspaces/ws-1',
        data: captureAny(named: 'data'),
      ),
    ).captured.last as Map<String, dynamic>;
    expect(cleared.containsKey('alert_label'), isTrue);
    expect(cleared['alert_label'], isNull);
  });
}

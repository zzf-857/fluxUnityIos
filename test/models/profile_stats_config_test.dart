import 'package:flutter_test/flutter_test.dart';
import 'package:unity_discussions/models/profile_stats_config.dart';

void main() {
  test('旧 connect 统计配置迁移到 Discourse Summary', () {
    final config = ProfileStatsConfig.fromJson({
      'enabledStats': ['daysVisited', 'topicsRepliedTo', 'likesReceivedUsers'],
      'layoutMode': 'grid',
      'columnsPerRow': 3,
      'dataSource': 'connect',
    });

    expect(config.dataSource, StatsDataSource.summary);
    expect(config.enabledStats, [ProfileStatType.daysVisited]);
    expect(config.columnsPerRow, 3);
  });
}

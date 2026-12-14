import 'package:flutter_test/flutter_test.dart';
import 'package:wuge/models/station_map.dart';
import 'package:wuge/services/ocr/parse_rules.dart';

void main() {
  group('丰巢', () {
    test('取件码 + 柜号关键词', () {
      final p = parseLine('【丰巢】取件码 12345678，请到丰巢柜取件');
      expect(p!.type, ParcelType.hive);
      expect(p.company, '丰巢');
      expect(p.pickupCode, '12345678');
    });

    test('丰巢柜15（数字在后）', () {
      final p = parseLine('请到丰巢柜15取件，取件码 12345678');
      expect(p!.type, ParcelType.hive);
      expect(p.number, 15);
      expect(p.pickupCode, '12345678');
    });

    test('15号丰巢柜（数字在前）', () {
      final p = parseLine('15号丰巢柜');
      expect(p!.type, ParcelType.hive);
      expect(p.number, 15);
    });
  });

  group('邮政 / 菜鸟驿站', () {
    test('取件码 31-3-8437 → 31号、3层、8437', () {
      final p = parseLine('【菜鸟驿站】您的包裹已到，取件码 31-3-8437');
      expect(p!.type, ParcelType.postal);
      expect(p.number, 31);
      expect(p.layer, '3');
      expect(p.pickupCode, '8437');
    });

    test('全角破折号变体', () {
      final p = parseLine('中国邮政 取件码 31—3—8437');
      expect(p!.type, ParcelType.postal);
      expect(p.number, 31);
      expect(p.layer, '3');
      expect(p.pickupCode, '8437');
    });

    test('货架关键词', () {
      final p = parseLine('请到31号货架取件，取件码 31-3-8437');
      expect(p!.type, ParcelType.postal);
      expect(p.number, 31);
    });

    test('纯数字码兜底（无关键词）', () {
      final p = parseLine('31-3-8437');
      expect(p!.type, ParcelType.postal);
      expect(p.number, 31);
      expect(p.pickupCode, '8437');
    });
  });

  group('京东 / 顺丰', () {
    test('京东取件码', () {
      final p = parseLine('京东快递已到，取件码 1234');
      expect(p!.type, ParcelType.area);
      expect(p.company, '京东');
      expect(p.pickupCode, '1234');
    });

    test('顺丰取件码', () {
      final p = parseLine('顺丰速运 取货码 5678');
      expect(p!.type, ParcelType.area);
      expect(p.company, '顺丰');
      expect(p.pickupCode, '5678');
    });
  });

  group('matchShelfId', () {
    final map = _tinyMap();

    test('邮政 31 只匹配 postal（内31）', () {
      final parsed = parseLine('取件码 31-3-8437')!;
      expect(matchShelfId(parsed, map), '内31');
    });

    test('丰巢 31 只匹配 hive', () {
      final parsed = parseLine('31号丰巢柜')!;
      expect(matchShelfId(parsed, map), 'hive31');
    });
  });

  test('parseAll 多个取件码去重', () {
    final items = parseAll('取件码 31-3-8437\n取件码 31-3-8437');
    expect(items.length, 1);
    expect(items.first.number, 31);
  });
}

StationMap _tinyMap() => const StationMap(
      name: 'test',
      width: 1000,
      height: 800,
      grid: 5,
      calibrated: false,
      shelves: [
        Shelf(
            id: '内31',
            label: '31',
            type: 'postal',
            number: 31,
            x: 550,
            y: 410,
            w: 60,
            h: 32,
            verified: true),
        Shelf(
            id: 'hive31',
            label: '31',
            type: 'hive',
            number: 31,
            x: 800,
            y: 10,
            w: 200,
            h: 40,
            verified: true),
      ],
      walls: [],
      doors: [],
      entrances: [],
    );

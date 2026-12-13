import 'package:flutter_test/flutter_test.dart';
import 'package:wuge/models/station_map.dart';
import 'package:wuge/services/ocr/parse_rules.dart';

void main() {
  group('parseLine 丰巢', () {
    test('15号丰巢柜', () {
      final p = parseLine('15号丰巢柜');
      expect(p, isNotNull);
      expect(p!.type, ParcelType.hive);
      expect(p.number, 15);
    });

    test('16号丰巢柜', () {
      final p = parseLine('16号丰巢柜');
      expect(p, isNotNull);
      expect(p!.type, ParcelType.hive);
      expect(p.number, 16);
    });

    test('带空格/全角括号变体', () {
      final p = parseLine('12 号丰巢柜');
      expect(p, isNotNull);
      expect(p!.number, 12);
    });
  });

  group('parseLine 邮政取件码', () {
    test('31-3-8437', () {
      final p = parseLine('31-3-8437');
      expect(p, isNotNull);
      expect(p!.type, ParcelType.postal);
      expect(p.number, 31);
      expect(p.layer, '3');
      expect(p.pickupCode, '8437');
    });

    test('全角破折号 / 中文横线变体', () {
      final p1 = parseLine('31—3—8437');
      final p2 = parseLine('31－3－8437');
      expect(p1, isNotNull);
      expect(p1!.number, 31);
      expect(p2, isNotNull);
      expect(p2!.number, 31);
    });
  });

  group('parseLine 京东/顺丰', () {
    test('京东', () {
      final p = parseLine('京东快递请到京东区取件');
      expect(p, isNotNull);
      expect(p!.type, ParcelType.area);
      expect(p.company, '京东');
    });

    test('顺丰', () {
      final p = parseLine('顺丰速运');
      expect(p, isNotNull);
      expect(p!.type, ParcelType.area);
      expect(p.company, '顺丰');
    });
  });

  test('parseAll 去重', () {
    final items = parseAll('15号丰巢柜\n15号丰巢柜\n31-3-8437');
    expect(items.length, 2);
  });

  test('matchShelfId 按类型区分：邮政31只匹配 postal', () {
    final map = _tinyMap();
    // 内31 = postal number 31
    final parsed = parseLine('31-3-8437')!;
    final id = matchShelfId(parsed, map);
    expect(id, '内31');
  });

  test('matchShelfId 丰巢只匹配 hive', () {
    final map = _tinyMap();
    final parsed = parseLine('31号丰巢柜')!;
    final id = matchShelfId(parsed, map);
    expect(id, 'hive31');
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

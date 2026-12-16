import 'package:flutter_test/flutter_test.dart';
import 'package:wuge/models/station_map.dart';
import 'package:wuge/services/ocr/parse_rules.dart';

void main() {
  group('验收示例', () {
    test('中通 / 22号丰巢柜 / 取件码311810', () {
      final orders = recognizeText(
        '中通快递：79167208939596\n'
        '建筑大学服务中心南侧22号丰巢柜\n'
        '取件码 311810\n'
        '待取件',
        _map(),
      );
      expect(orders.length, 1);
      final o = orders.first.order;
      expect(o.pickupCode, '311810');
      expect(o.shelfNumber, 22);
      expect(o.shelfType, 'hive');
      expect(o.location, '建筑大学服务中心南侧');
      expect(o.cabinetName, '丰巢');
      expect(o.carrier, isNull); // 不再提取快递公司
      expect(o.trackingNumber, '79167208939596');
      expect(o.deliveryStatus, '待取件');
      expect(o.confirmationRequired, false);
      expect(orders.first.shelfId, '22');
    });
  });

  group('去向由柜机 / 位置决定（不按快递公司）', () {
    test('丰巢 → hive', () {
      final o = recognizeText('取件码 123456，请到丰巢柜取件', _map()).first.order;
      expect(o.shelfType, 'hive');
      expect(o.cabinetName, '丰巢');
    });

    test('邮政快递放到丰巢 → 也按丰巢(hive)，不按邮政', () {
      final o = recognizeText('邮政快递 取件码 123456，请到丰巢柜15取件', _map()).first.order;
      expect(o.cabinetName, '丰巢');
      expect(o.shelfType, 'hive');
      expect(o.shelfNumber, 15);
    });

    test('七舍菜鸟驿站 → postal', () {
      final r = recognizeText('七舍菜鸟驿站 取件码 31-3-8437', _map()).first;
      expect(r.order.cabinetName, '菜鸟驿站');
      expect(r.order.shelfType, 'postal');
      expect(r.order.shelfNumber, 31);
      expect(r.shelfId, '内31');
    });

    test('京东 → 京东区(area)', () {
      final r = recognizeText('京东快递 取件码 1234', _map()).first;
      expect(r.order.cabinetName, '京东');
      expect(r.order.shelfType, 'area');
      expect(r.shelfId, '京东');
    });

    test('顺丰 → 顺丰区(area)', () {
      final r = recognizeText('顺丰速运 取货码 5678', _map()).first;
      expect(r.order.cabinetName, '顺丰');
      expect(r.order.shelfType, 'area');
      expect(r.shelfId, '顺丰');
    });
  });

  group('取件码', () {
    test('取货码关键词', () {
      final o = recognizeText('取货码 123456', _map()).first.order;
      expect(o.pickupCode, '123456');
    });

    test('分段取件码保留原始字符串', () {
      final o = recognizeText('取件码 31-3-8437', _map()).first.order;
      expect(o.pickupCode, '31-3-8437');
    });

    test('全角破折号', () {
      final o = recognizeText('取件码 31—3—8437', _map()).first.order;
      expect(o.pickupCode, '31—3—8437');
    });
  });

  group('货架号', () {
    test('数字在前：15号丰巢柜', () {
      final o = recognizeText('15号丰巢柜', _map()).first.order;
      expect(o.shelfNumber, 15);
      expect(o.shelfType, 'hive');
    });

    test('数字在后：丰巢柜15', () {
      final o = recognizeText('请到丰巢柜15取件，取件码 12345678', _map()).first.order;
      expect(o.shelfNumber, 15);
      expect(o.shelfType, 'hive');
    });

    test('从分段取件码第一段推导货架号', () {
      final o = recognizeText('取件码 31-3-8437', _map()).first.order;
      expect(o.shelfNumber, 31);
      expect(o.shelfType, 'postal');
    });
  });

  test('物流单号不作为取件码', () {
    final orders = recognizeText(
      '快递单号 79167208939596\n取件码 311810',
      _map(),
    );
    expect(orders.first.order.trackingNumber, '79167208939596');
    expect(orders.first.order.pickupCode, '311810');
  });

  test('无关商品/广告内容被忽略', () {
    final orders = recognizeText('包邮 9.9元 好评返现 爆款热卖', _map());
    expect(orders, isEmpty);
  });

  test('真实截图文本（丰巢快递柜 + 商品广告噪声）', () {
    final orders = recognizeText(
      '丰巢快递柜 导航\n'
      '建筑大学服务中心南侧22号丰巢柜\n'
      '取件码311810>\n'
      '中通快递:79167208939596\n'
      '待取件\n'
      '大促价¥9.6 已抢12件 ¥19 本店已拼4.1万件\n'
      '98mm 230mm 65mm',
      _map(),
    );
    expect(orders.length, 1);
    final o = orders.first.order;
    expect(o.pickupCode, '311810');
    expect(o.shelfNumber, 22);
    expect(o.shelfType, 'hive');
    expect(o.location, '建筑大学服务中心南侧');
    expect(o.cabinetName, '丰巢');
    expect(o.trackingNumber, '79167208939596');
    expect(o.deliveryStatus, '待取件');
    expect(orders.first.shelfId, '22');
  });

  test('真实截图文本（建大七舍菜鸟驿站 + 邮政快递包裹）', () {
    final orders = recognizeText(
      '已签收\n'
      '取件码31-3-8437\n'
      '当天取走逾期三日未取原路退回建大七舍菜鸟驿站拼多多店\n'
      '邮政快递包裹:9841793238437\n'
      '订单编号:261207-360584374...0877\n'
      '收货地址:辽宁省沈阳市浑南区浑南东路9展开\n'
      '大促价¥8.49 已抢23件 ¥2.99',
      _map(),
    );
    expect(orders.length, 1);
    final o = orders.first.order;
    expect(o.pickupCode, '31-3-8437');
    expect(o.shelfNumber, 31);
    expect(o.shelfType, 'postal');
    expect(o.cabinetName, '菜鸟驿站');
    expect(o.trackingNumber, '9841793238437');
    expect(o.deliveryStatus, '已签收');
    expect(orders.first.shelfId, '内31');
  });
}

StationMap _map() => const StationMap(
      name: 'test',
      width: 1000,
      height: 800,
      grid: 5,
      calibrated: false,
      shelves: [
        Shelf(id: '22', label: '22', type: 'hive', number: 22, x: 0, y: 0, w: 10, h: 10, verified: true),
        Shelf(id: '15', label: '15', type: 'hive', number: 15, x: 0, y: 0, w: 10, h: 10, verified: true),
        Shelf(id: '内31', label: '31', type: 'postal', number: 31, x: 0, y: 0, w: 10, h: 10, verified: true),
        Shelf(id: '京东', label: '京东', type: 'area', number: null, x: 0, y: 0, w: 10, h: 10, verified: true),
        Shelf(id: '顺丰', label: '顺丰', type: 'area', number: null, x: 0, y: 0, w: 10, h: 10, verified: true),
      ],
      walls: [],
      doors: [],
      entrances: [],
    );

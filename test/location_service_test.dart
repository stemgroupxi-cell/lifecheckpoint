import 'package:flutter_test/flutter_test.dart';
import 'package:life_checkpoint/utils/location_service.dart';

void main() {
  group('LocationService offline Haversine & compass bearing', () {
    test('distanceInKm returns 0 for identical coordinates', () {
      final km = LocationService.distanceInKm(14.5822, 120.9882, 14.5822, 120.9882);
      expect(km, closeTo(0.0, 0.0001));
    });

    test('distanceInKm matches known Manila and Philippine distances', () {
      // Paco reference (14.5822, 120.9882) to Rizal Memorial Sports Complex (14.5633, 120.9922) ~ 2.15 km
      final pacoToRizal = LocationService.distanceInKm(
        14.5822,
        120.9882,
        14.5633,
        120.9922,
      );
      expect(pacoToRizal, greaterThan(1.8));
      expect(pacoToRizal, lessThan(2.5));

      // Manila (14.5995, 120.9842) to Cebu City (10.3157, 123.8854) ~ 572 km
      final manilaToCebu = LocationService.distanceInKm(
        14.5995,
        120.9842,
        10.3157,
        123.8854,
      );
      expect(manilaToCebu, greaterThan(555));
      expect(manilaToCebu, lessThan(590));
    });

    test('bearingTo computes accurate cardinal directions and bounded degrees', () {
      final north = LocationService.bearingTo(14.58, 120.98, 15.58, 120.98);
      expect(north.cardinal, 'N');
      expect(north.degrees, inInclusiveRange(0.0, 360.0));

      final east = LocationService.bearingTo(14.58, 120.98, 14.58, 121.98);
      expect(east.cardinal, 'E');
      expect(east.degrees, closeTo(90.0, 1.5));

      final south = LocationService.bearingTo(14.58, 120.98, 13.58, 120.98);
      expect(south.cardinal, 'S');
      expect(south.degrees, closeTo(180.0, 1.0));

      final west = LocationService.bearingTo(14.58, 120.98, 14.58, 119.98);
      expect(west.cardinal, 'W');
      expect(west.degrees, closeTo(270.0, 1.5));

      final northeast = LocationService.bearingTo(14.58, 120.98, 15.58, 121.98);
      expect(northeast.cardinal, 'NE');
    });
  });
}

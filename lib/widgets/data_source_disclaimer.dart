import 'package:flutter/material.dart';
import '../utils/app_theme.dart';

class DataSourceDisclaimer extends StatelessWidget {
  final bool isDark;
  final bool isFil;
  final bool includeRouting;

  const DataSourceDisclaimer({
    super.key,
    required this.isDark,
    required this.isFil,
    this.includeRouting = false,
  });

  @override
  Widget build(BuildContext context) {
    final borderColor = isDark ? AppTheme.darkBorder : AppTheme.lightBorder;
    final bgColor = isDark ? AppTheme.darkCard : AppTheme.surfaceBg;
    final titleColor = isDark ? Colors.white : AppTheme.darkSlate;
    final bodyColor = isDark ? Colors.white70 : AppTheme.mutedSlate;

    final sources = includeRouting
        ? (isFil
            ? 'Pinagmulan ng Datos: OpenStreetMap & OSRM (mapa at ruta) • Manila DRRMO (opisyal na shelters at flood corridors).'
            : 'Data Sources: OpenStreetMap & OSRM (maps & street routing) • Manila DRRMO (official shelters & flood corridors).')
        : (isFil
            ? 'Pinagmulan ng Datos: Open-Meteo (panahon at heat index) • USGS (lindol) • Manila DRRMO (opisyal na abiso at flood status).'
            : 'Data Sources: Open-Meteo (weather & heat index) • USGS (seismic feed) • Manila DRRMO (official advisories & flood status).');

    final notice = isFil
        ? 'Ang LifeCheckpoint ay isang community disaster preparedness tool at hindi pumapalit sa opisyal na babala ng PAGASA, PHIVOLCS, NDRRMC, at Manila DRRMO. Sundin palagi ang utos ng lokal na awtoridad.'
        : 'LifeCheckpoint is a community preparedness & decision-support tool and does not replace official PAGASA, PHIVOLCS, NDRRMC, or Manila DRRMO directives. Always prioritize official evacuation orders.';

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 18,
            color: isDark ? Colors.lightBlue.shade200 : AppTheme.primaryNavy,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isFil
                      ? 'Pinagmulan ng Datos at Opisyal na Paalala'
                      : 'Data Attribution & Official Notice',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: titleColor,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  sources,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: bodyColor,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  notice,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: bodyColor,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

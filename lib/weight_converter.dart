class WeightConverter {
  static const double kgToPoundsFactor = 2.20462;
  static const int poundToOunces = 16;
  
  static Map<String, double> convertKgToPoundsAndOunces(double kg) {
    // Convert kg to total pounds
    double totalPounds = kg * kgToPoundsFactor;
    
    // Get whole pounds
    int wholePounds = totalPounds.floor();
    
    // Get remaining weight in ounces
    double remainingPounds = totalPounds - wholePounds;
    double ounces = remainingPounds * poundToOunces;
    
    return {
      'pounds': wholePounds.toDouble(),
      'ounces': double.parse(ounces.toStringAsFixed(2))
    };
  }
  
  static String formatWeight(double kg) {
    var converted = convertKgToPoundsAndOunces(kg);
    return '${converted['pounds']!.toInt()} lbs ${converted['ounces']} oz';
  }
}
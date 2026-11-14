import Foundation

package func dashboardChartHeight(_ raw: String?) -> CGFloat {
  switch raw {
  case "SMALLER": 70
  case "NORMAL": 140
  case "BIGGER": 210
  case "TWOX": 280
  case "THREEX": 420
  case "FOURX": 560
  case "FIVEX": 700
  default: 190
  }
}

package func dashboardPlotHeight(_ configuration: [String: String], compact: Bool) -> CGFloat {
  let height = dashboardChartHeight(configuration["HEIGHT"])
  return compact ? 55 + height / 3 : height
}

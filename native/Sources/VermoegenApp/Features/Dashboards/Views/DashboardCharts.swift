import AppContracts
import AppInterface
import Charts
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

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

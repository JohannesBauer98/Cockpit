import AppContracts
import AppInterface
import Charts
import DesignSystem
import Foundation
import SwiftUI

package enum AllocationStyle {
  package static let accent = Color(red: 0.13, green: 0.34, blue: 0.23)
  package static let holdingColors = [
    WorkbenchStyle.adaptive(light: (0.13, 0.34, 0.23), dark: (0.27, 0.58, 0.39)),
    WorkbenchStyle.adaptive(light: (0.23, 0.46, 0.31), dark: (0.38, 0.69, 0.52)),
    WorkbenchStyle.adaptive(light: (0.33, 0.53, 0.24), dark: (0.48, 0.70, 0.34)),
    WorkbenchStyle.adaptive(light: (0.44, 0.61, 0.27), dark: (0.60, 0.76, 0.39)),
    WorkbenchStyle.adaptive(light: (0.58, 0.69, 0.42), dark: (0.72, 0.81, 0.53)),
    WorkbenchStyle.adaptive(light: (0.29, 0.59, 0.40), dark: (0.54, 0.78, 0.62)),
    WorkbenchStyle.adaptive(light: (0.66, 0.77, 0.55), dark: (0.77, 0.87, 0.68)),
  ]
  package static let other = WorkbenchStyle.adaptive(
    light: (0.66, 0.67, 0.66), dark: (0.53, 0.55, 0.54))
}

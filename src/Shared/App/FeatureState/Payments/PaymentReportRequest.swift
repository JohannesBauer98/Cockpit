import AppContracts
import AppPresentation
import PortfolioCore

package func paymentReport(_ request: ReportAnalysisRequest, mode: PaymentMode, gross: Bool) throws
  -> (PaymentReport, OverviewOptions)
{
  let context = try request.prepare()
  let options = reportOptionsWithStart(context)
  guard options.from != nil else {
    throw ViewInputError(L10n.text("The start of the reporting period is unknown."))
  }
  return (try calculatePayments(context.document, options: options, mode: mode, gross: gross), options)
}

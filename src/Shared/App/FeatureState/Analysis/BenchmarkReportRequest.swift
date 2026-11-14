import AppPresentation
import PortfolioCore

package func benchmarkReport(_ request: ReportAnalysisRequest, securityId: String) throws
  -> BenchmarkResult
{
  let context = try request.prepare()
  return try calculateBenchmark(
    context.document, securityId: securityId, options: reportOptionsWithStart(context))
}

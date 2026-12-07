import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Dedicated CSV export and transactional local data reset screen.
public struct DataManagementView: View {
    @Environment(\.modelContext) private var modelContext

    @Bindable var viewModel: SettingsViewModel
    @State private var isConfirmingResetStepOne = false
    @State private var isConfirmingResetStepTwo = false

    private let onDataReset: (() -> Void)?

    public init(viewModel: SettingsViewModel, onDataReset: (() -> Void)? = nil) {
        self.viewModel = viewModel
        self.onDataReset = onDataReset
    }

    public var body: some View {
        List {
            if let errorMessage = viewModel.errorMessage {
                Section {
                    feedbackRow(errorMessage, isError: true)
                }
            } else if let statusMessage = viewModel.lastStatusMessage {
                Section {
                    feedbackRow(statusMessage, isError: false)
                }
            }

            Section {
                ForEach(PocketCSVExportDataset.allCases) { dataset in
                    let count = viewModel.recordCounts.count(for: dataset)
                    Button {
                        Task {
                            await viewModel.prepareCSVExport(for: dataset, from: modelContext)
                        }
                    } label: {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: PocketSpacing.sm) {
                                exportLeadingBlock(dataset, count: count)
                                Spacer(minLength: PocketSpacing.xs)
                                exportTrailingLabel
                            }

                            VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                                exportLeadingBlock(dataset, count: count)
                                exportTrailingLabel
                            }
                        }
                        .frame(minHeight: PocketSpacing.minTouchTarget)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.isExporting || viewModel.isResettingData)
                    .accessibilityLabel("Export \(dataset.displayName) CSV, \(count) record\(count == 1 ? "" : "s")")
                }
            } header: {
                Text("Export Local Data (CSV)")
                    .pocketAccessibilityHeading()
            } footer: {
                Text("CSV files are exported locally using integer-paise precision in INR (₹) and include both original shared bill totals and your personal share. Exported CSV files are standard unencrypted documents containing personal financial records—store and share them carefully.")
            }

            Section {
                VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                    Text("Removes all local expenses, budgets, friends, groups, settlements, and payment reminders on this device and cancels pending reminder alerts. Your Appearance and Week Start settings are kept.")
                        .pocketText(.caption, color: PocketColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    PocketButton(
                        viewModel.isResettingData ? "Deleting Local Data..." : "Delete All Pocket Data",
                        systemImage: PocketIcons.Action.delete,
                        variant: .destructive,
                        isDisabled: viewModel.isResettingData || viewModel.isExporting
                    ) {
                        isConfirmingResetStepOne = true
                    }
                    .accessibilityIdentifier(PocketAccessibilityID.actionDeleteAllData)
                }
                .padding(.vertical, PocketSpacing.xs)
            } header: {
                Text("Reset Local Ledger")
                    .pocketAccessibilityHeading()
            } footer: {
                Text("This action affects only your on-device SwiftData store and cannot be undone.")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .pocketCanvasBackground()
        .navigationTitle("Data Management")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            viewModel.refreshRecordCounts(using: modelContext)
        }
        .onAppear {
            viewModel.refreshRecordCounts(using: modelContext)
        }
        .fileExporter(
            isPresented: $viewModel.isPresentingFileExporter,
            document: viewModel.exportDocument,
            contentType: .commaSeparatedText,
            defaultFilename: viewModel.exportFilename
        ) { result in
            viewModel.handleFileExporterCompletion(result)
        }
        .confirmationDialog(
            "Delete All Pocket Data?",
            isPresented: $isConfirmingResetStepOne,
            titleVisibility: .visible
        ) {
            Button("Continue to Final Confirmation", role: .destructive) {
                isConfirmingResetStepTwo = true
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("All \(viewModel.recordCounts.totalCount) local expenses, budgets, friends, groups, settlements, and reminders will be permanently deleted, and scheduled reminder notifications will be cancelled.")
        }
        .alert("Permanently Delete Everything?", isPresented: $isConfirmingResetStepTwo) {
            Button("Delete Permanently", role: .destructive) {
                Task {
                    if await viewModel.deleteAllPocketData(in: modelContext) != nil {
                        onDataReset?()
                    }
                }
            }
            Button("Keep My Data", role: .cancel) {}
        } message: {
            Text("Please confirm permanent deletion. Export any CSV backups you want to keep before continuing.")
        }
    }

    private func exportLeadingBlock(_ dataset: PocketCSVExportDataset, count: Int) -> some View {
        HStack(spacing: PocketSpacing.sm) {
            Image(systemName: dataset.symbolName)
                .font(.body.weight(.semibold))
                .foregroundStyle(PocketColors.receivableText)
                .frame(width: 32, height: 32)
                .background(PocketColors.softMint)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(dataset.displayName)
                    .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                Text("\(count) record\(count == 1 ? "" : "s") · \(dataset.subtitle)")
                    .pocketText(.caption, color: PocketColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var exportTrailingLabel: some View {
        HStack(spacing: 4) {
            Text("Export CSV")
                .pocketText(.caption, color: PocketColors.receivableText)
            Image(systemName: "square.and.arrow.up")
                .font(.caption.weight(.semibold))
                .foregroundStyle(PocketColors.receivableText)
                .accessibilityHidden(true)
        }
    }

    private func feedbackRow(_ message: String, isError: Bool) -> some View {
        HStack(spacing: PocketSpacing.xs) {
            Image(systemName: isError ? PocketIcons.Status.budgetExceeded : PocketIcons.Status.settled)
                .foregroundStyle(isError ? PocketColors.dangerText : PocketColors.receivableText)
                .accessibilityHidden(true)
            Text(message)
                .pocketText(.secondary, color: PocketColors.textPrimary)
        }
    }
}

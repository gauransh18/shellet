import SwiftUI

// The home screen of each skin. They lay out the same `HomeModel` three ways;
// none of them owns state beyond its own entrance animation.

// MARK: - Night Rack

extension Neon {
    struct Home: View {
        let model: HomeModel

        @State private var tilesShown = HomeReveal.played
        @Environment(\.dynamicTypeSize) private var typeSize
        @Environment(\.horizontalSizeClass) private var sizeClass
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    RackHeader(machines: model.machines, statuses: model.statuses,
                               nearbyIDs: model.nearby.map(\.id), isBrowsing: model.isBrowsing,
                               onAdd: model.addManually, onSettings: model.openSettings)

                    if let message = model.lastError {
                        ErrorBanner(message: message, onDismiss: model.dismissError)
                            // Sideways, so it never fights the scroll view; the ✕ stays.
                            .feelDragToDismiss(edge: .trailing) { model.dismissError() }
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    if model.isEmpty {
                        EmptyMachines(onAdd: model.addManually)
                            .transition(.opacity)
                    } else if model.machines.isEmpty {
                        FirstComputerHint()
                            .transition(.opacity)
                    }

                    if !model.machines.isEmpty {
                        section("Your computers", count: model.machines.count) {
                            LazyVGrid(columns: homeColumns(typeSize: typeSize, sizeClass: sizeClass, spacing: 12), spacing: 12) {
                                ForEach(Array(model.machines.enumerated()), id: \.element.id) { index, machine in
                                    Button { model.open(machine) } label: {
                                        MachineTile(machine: machine, status: model.status(machine),
                                                    isConnecting: model.connectingID == machine.id)
                                    }
                                    .buttonStyle(PressableStyle())
                                    .hoverEffect(.lift)
                                    .contextMenu { MachineMenu(machine: machine, model: model) }
                                    .transition(.scale(scale: 0.85).combined(with: .opacity))
                                    .opacity(tilesShown || reduceMotion ? 1 : 0)
                                    .offset(y: tilesShown || reduceMotion ? 0 : 14)
                                    .animation(Theme.settle.delay(Double(min(index, 8)) * 0.05), value: tilesShown)
                                }
                            }
                        }
                    }

                    if !model.nearby.isEmpty {
                        section("Nearby", count: model.nearby.count, scanning: model.isBrowsing) {
                            VStack(spacing: 0) {
                                ForEach(Array(model.nearby.enumerated()), id: \.element.id) { index, service in
                                    // One view per element: the divider lives inside the row's stack.
                                    VStack(spacing: 0) {
                                        if index > 0 { Divider().overlay(Theme.edge).padding(.leading, 68) }
                                        NearbyRow(service: service) { model.add(service) }
                                    }
                                    .transition(.move(edge: .leading).combined(with: .opacity))
                                }
                            }
                            .bay()
                        }
                        .transition(.opacity)
                    }

                    if let failure = model.browseFailure {
                        Label(failure, systemImage: "wifi.exclamationmark")
                            .font(.footnote)
                            .foregroundStyle(Theme.amber)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 40)
                .frame(maxWidth: 980)
                .frame(maxWidth: .infinity)
                .animation(Theme.settle, value: model.machines.map(\.id))
                .animation(Theme.settle, value: model.nearby.map(\.id))
                .animation(Feel.toast, value: model.lastError)
            }
            .scrollIndicators(.hidden)
            .background { RackBackdrop() }
            .onAppear {
                tilesShown = true
                HomeReveal.played = true
            }
        }

        private func section<Content: View>(_ title: String, count: Int, scanning: Bool = false,
                                            @ViewBuilder content: () -> Content) -> some View {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    if scanning { RadarPulse(size: 16) }
                    Text(title)
                        .font(.system(.title3, design: .rounded).weight(.semibold))
                        .tracking(-0.3)
                        .foregroundStyle(.white.opacity(0.9))
                    Text("\(count)")
                        .font(.system(.subheadline, design: .monospaced).weight(.medium))
                        .foregroundStyle(Theme.tertiaryText)
                        .contentTransition(.numericText())
                }
                .padding(.leading, 4)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                content()
            }
        }
    }
}

// MARK: - Paper

extension Paper {
    struct Home: View {
        let model: HomeModel

        @State private var tilesShown = HomeReveal.played
        @Environment(\.dynamicTypeSize) private var typeSize
        @Environment(\.horizontalSizeClass) private var sizeClass
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 40) {
                    RackHeader(machines: model.machines, statuses: model.statuses,
                               nearbyIDs: model.nearby.map(\.id), isBrowsing: model.isBrowsing,
                               onAdd: model.addManually, onSettings: model.openSettings)

                    if let message = model.lastError {
                        ErrorBanner(message: message, onDismiss: model.dismissError)
                            // Sideways, so it never fights the scroll view; the ✕ stays.
                            .feelDragToDismiss(edge: .trailing) { model.dismissError() }
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    if model.isEmpty {
                        EmptyMachines(onAdd: model.addManually)
                            .transition(.opacity)
                    } else if model.machines.isEmpty {
                        FirstComputerHint()
                            .transition(.opacity)
                    }

                    if !model.machines.isEmpty {
                        section("Your computers", count: model.machines.count) {
                            LazyVGrid(columns: homeColumns(typeSize: typeSize, sizeClass: sizeClass, spacing: 12), spacing: 12) {
                                ForEach(Array(model.machines.enumerated()), id: \.element.id) { index, machine in
                                    Button { model.open(machine) } label: {
                                        MachineTile(machine: machine, status: model.status(machine),
                                                    isConnecting: model.connectingID == machine.id)
                                    }
                                    .buttonStyle(PressableStyle())
                                    .hoverEffect(.highlight)
                                    .contextMenu { MachineMenu(machine: machine, model: model) }
                                    .transition(.opacity)
                                    .opacity(tilesShown || reduceMotion ? 1 : 0)
                                    .offset(y: tilesShown || reduceMotion ? 0 : 12)
                                    .animation(Theme.reveal.delay(Double(min(index, 8)) * 0.08), value: tilesShown)
                                }
                            }
                        }
                    }

                    if !model.nearby.isEmpty {
                        section("Nearby", count: model.nearby.count, scanning: model.isBrowsing) {
                            VStack(spacing: 0) {
                                ForEach(Array(model.nearby.enumerated()), id: \.element.id) { index, service in
                                    VStack(spacing: 0) {
                                        if index > 0 { Rectangle().fill(Theme.border).frame(height: 1).padding(.leading, 64) }
                                        NearbyRow(service: service) { model.add(service) }
                                    }
                                    .transition(.opacity)
                                }
                            }
                            .card()
                        }
                        .transition(.opacity)
                    }

                    if let failure = model.browseFailure {
                        Label(failure, systemImage: "wifi.exclamationmark")
                            .font(.footnote)
                            .foregroundStyle(Theme.yellow.text)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 56)
                .frame(maxWidth: 980)
                .frame(maxWidth: .infinity)
                .animation(Theme.settle, value: model.machines.map(\.id))
                .animation(Theme.settle, value: model.nearby.map(\.id))
                .animation(Feel.toast, value: model.lastError)
            }
            .scrollIndicators(.hidden)
            .background { PaperBackdrop() }
            .onAppear {
                tilesShown = true
                HomeReveal.played = true
            }
        }

        private func section<Content: View>(_ title: String, count: Int, scanning: Bool = false,
                                            @ViewBuilder content: () -> Content) -> some View {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title)
                        .font(.editorial(.title2))
                        .tracking(-0.4)
                        .foregroundStyle(Theme.ink)
                    Text("\(count)")
                        .font(.meta(.subheadline))
                        .foregroundStyle(Theme.faint)
                        .contentTransition(.numericText())
                    Spacer()
                    if scanning {
                        HStack(spacing: 6) {
                            PulseDot(size: 12)
                            Text("scanning").font(.meta(.caption)).foregroundStyle(Theme.muted)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                content()
            }
        }
    }
}

// MARK: - Console

extension Console {
    struct Home: View {
        let model: HomeModel

        @State private var tilesShown = HomeReveal.played
        @Environment(\.dynamicTypeSize) private var typeSize
        @Environment(\.horizontalSizeClass) private var sizeClass
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    RackHeader(machines: model.machines, statuses: model.statuses,
                               nearbyIDs: model.nearby.map(\.id), isBrowsing: model.isBrowsing,
                               onAdd: model.addManually, onSettings: model.openSettings)

                    if let message = model.lastError {
                        ErrorBanner(message: message, onDismiss: model.dismissError)
                            // Sideways, so it never fights the scroll view; the ✕ stays.
                            .feelDragToDismiss(edge: .trailing) { model.dismissError() }
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    if model.isEmpty {
                        EmptyMachines(onAdd: model.addManually)
                            .transition(.opacity)
                    } else if model.machines.isEmpty {
                        FirstComputerHint()
                            .transition(.opacity)
                    }

                    if !model.machines.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            ZoneLabel(label: "Units", readout: String(format: "%02d registered", model.machines.count))
                            // Spacing 0 and a centred 1px stroke per cell: neighbours share one rule.
                            LazyVGrid(columns: homeColumns(typeSize: typeSize, sizeClass: sizeClass, spacing: 0), spacing: 0) {
                                ForEach(Array(model.machines.enumerated()), id: \.element.id) { index, machine in
                                    Button { model.open(machine) } label: {
                                        MachineTile(machine: machine, unit: Theme.unitID(index),
                                                    status: model.status(machine),
                                                    isConnecting: model.connectingID == machine.id)
                                    }
                                    .buttonStyle(CellPressStyle())
                                    .overlay(Rectangle().stroke(Theme.rule, lineWidth: 1))
                                    .hoverEffect(.highlight)
                                    .contextMenu { MachineMenu(machine: machine, model: model) }
                                    .transition(.opacity)
                                    .opacity(tilesShown || reduceMotion ? 1 : 0)
                                    .animation(Theme.reveal.delay(Double(min(index, 8)) * 0.07), value: tilesShown)
                                }
                            }
                            .padding(0.5)
                        }
                    }

                    if !model.nearby.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            ZoneLabel(label: "Nearby // Bonjour",
                                      readout: model.isBrowsing ? "scanning" : String(format: "%02d found", model.nearby.count))
                            VStack(spacing: 0) {
                                ForEach(Array(model.nearby.enumerated()), id: \.element.id) { index, service in
                                    VStack(spacing: 0) {
                                        if index > 0 { Rule() }
                                        NearbyRow(service: service) { model.add(service) }
                                    }
                                    .transition(.opacity)
                                }
                            }
                            .compartment()
                        }
                        .transition(.opacity)
                    }

                    if let failure = model.browseFailure {
                        Label(failure, systemImage: "wifi.exclamationmark")
                            .font(.data(.caption2))
                            .textCase(.uppercase)
                            .foregroundStyle(Theme.hazard)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 48)
                .frame(maxWidth: 980)
                .frame(maxWidth: .infinity)
                .animation(Theme.snap, value: model.machines.map(\.id))
                .animation(Theme.snap, value: model.nearby.map(\.id))
                .animation(Feel.toast, value: model.lastError)
            }
            .scrollIndicators(.hidden)
            .background { ScanlineBackdrop() }
            .onAppear {
                tilesShown = true
                HomeReveal.played = true
            }
        }
    }
}

import SwiftUI
import SwiftData
import Combine

enum ClientFilter: Hashable {
    case all
    case unassigned
    case client(PersistentIdentifier)
}

extension Color {
    init(hex: String) {
        let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: clean).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}

struct LiveTimerText: View {
    let startTime: Date
    @State private var now: Date = Date()
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        let interval = max(0, now.timeIntervalSince(startTime))
        let totalSeconds = Int(interval)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        
        Text(String(format: "%02d:%02d:%02d", hours, minutes, seconds))
            .font(.system(.title2, design: .monospaced).bold())
            .foregroundStyle(.green)
            .onReceive(timer) { input in
                now = input
            }
    }
}

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Project.name) private var projects: [Project]
    @Query(sort: \Client.name) private var clients: [Client]
    @Query(filter: #Predicate<TimeEntry> { $0.endTime == nil }) private var activeEntries: [TimeEntry]
    
    @State private var selectedProject: Project?
    @State private var isManagingClients = false
    @State private var showArchivedProjects = false
    @State private var projectToDelete: Project?

    @State private var searchText = ""
    @State private var selectedClientFilter: ClientFilter = .all

    var visibleProjects: [Project] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)

        return projects.filter { project in
            if !showArchivedProjects && project.isArchived {
                return false
            }

            switch selectedClientFilter {
            case .all:
                break
            case .unassigned:
                if project.client != nil && project.client?.isArchived != true {
                    return false
                }
            case .client(let clientID):
                if project.client?.id != clientID {
                    return false
                }
            }

            if !query.isEmpty {
                let matchesProject = project.name.range(
                    of: query,
                    options: [.caseInsensitive, .diacriticInsensitive]
                ) != nil
                let matchesClient = project.client?.name.range(
                    of: query,
                    options: [.caseInsensitive, .diacriticInsensitive]
                ) != nil
                return matchesProject || matchesClient
            }

            return true
        }
    }

    var activeClients: [Client] {
        clients.filter { !$0.isArchived }
    }

    var unassignedProjects: [Project] {
        visibleProjects.filter { $0.client == nil || $0.client?.isArchived == true }
    }

    var isFilterActive: Bool {
        selectedClientFilter != .all || !searchText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selectedProject) {
                ForEach(activeClients) { client in
                    let clientProjects = visibleProjects.filter { $0.client == client }
                    if !clientProjects.isEmpty {
                        Section(client.name) {
                            ForEach(clientProjects) { project in
                                projectRowView(for: project)
                            }
                        }
                        .id("\(client.id)-\(client.name)")
                    }
                }

                if !unassignedProjects.isEmpty {
                    Section(activeClients.isEmpty ? "Svi projekti" : "Bez klijenta") {
                        ForEach(unassignedProjects) { project in
                            projectRowView(for: project)
                        }
                    }
                }

                if visibleProjects.isEmpty && isFilterActive {
                    ContentUnavailableView {
                        Label("Nema rezultata", systemImage: "magnifyingglass")
                    } description: {
                        Text("Nijedan projekt ne odgovara zadanim filtrima.")
                    } actions: {
                        Button("Poništi filtre") {
                            searchText = ""
                            selectedClientFilter = .all
                        }
                    }
                }
            }
            .searchable(text: $searchText, placement: .sidebar, prompt: "Projekt ili klijent...")
            .navigationTitle("Projekti")
            .toolbar {
                ToolbarItemGroup {
                    Menu {
                        Button {
                            selectedClientFilter = .all
                        } label: {
                            Label("Svi klijenti", systemImage: selectedClientFilter == .all ? "checkmark" : "")
                        }

                        Button {
                            selectedClientFilter = .unassigned
                        } label: {
                            Label("Bez klijenta", systemImage: selectedClientFilter == .unassigned ? "checkmark" : "")
                        }

                        if !activeClients.isEmpty {
                            Divider()
                            ForEach(activeClients) { client in
                                Button {
                                    selectedClientFilter = .client(client.id)
                                } label: {
                                    Label(
                                        client.name,
                                        systemImage: selectedClientFilter == .client(client.id) ? "checkmark" : ""
                                    )
                                }
                            }
                        }
                    } label: {
                        Label(
                            "Filtriraj",
                            systemImage: selectedClientFilter == .all
                                ? "line.3.horizontal.decrease.circle"
                                : "line.3.horizontal.decrease.circle.fill"
                        )
                    }
                    .help("Filtriraj projekte po klijentu")

                    Button {
                        showArchivedProjects.toggle()
                    } label: {
                        Label(
                            showArchivedProjects ? "Sakrij arhivirane" : "Prikaži arhivirane",
                            systemImage: showArchivedProjects ? "archivebox.fill" : "archivebox"
                        )
                    }
                    .help(showArchivedProjects ? "Sakrij arhivirane projekte" : "Prikaži arhivirane projekte")

                    Menu {
                        Button("Izradi sigurnosnu kopiju (Backup)...") {
                            BackupManager.exportBackup(clients: clients, projects: projects)
                        }
                        Button("Vrati podatke iz kopije (Restore)...") {
                            BackupManager.importBackup(into: modelContext)
                        }
                        Divider()
                        Button("Otvori mapu tjednih kopija...") {
                            BackupManager.openAutoBackupFolder()
                        }
                    } label: {
                        Label("Backup", systemImage: "externaldrive")
                    }
                    .help("Sigurnosna kopija i povrat baze")

                    Button(action: { isManagingClients = true }) {
                        Label("Klijenti", systemImage: "person.2")
                    }
                    .help("Upravljaj klijentima")

                    Button(action: addSampleProject) {
                        Label("Novi projekt", systemImage: "plus")
                    }
                    .help("Dodaj novi projekt")
                }
            }
        } detail: {
            if let project = selectedProject {
                ProjectDetailView(
                    project: project,
                    clients: clients,
                    activeEntry: activeEntries.first,
                    onRequestDeleteProject: { projectToDelete = project }
                )
            } else {
                ContentUnavailableView(
                    "Odaberi projekt",
                    systemImage: "clock",
                    description: Text("Odaberi projekt s lijeve strane ili dodaj novi pomoću +.")
                )
            }
        }
        .frame(minWidth: 860, minHeight: 600)
        .sheet(isPresented: $isManagingClients) {
            ClientManagerSheet(clients: clients)
        }
        .alert(
            "Brisanje projekta",
            isPresented: Binding(
                get: { projectToDelete != nil },
                set: { if !$0 { projectToDelete = nil } }
            ),
            presenting: projectToDelete
        ) { project in
            Button("Odustani", role: .cancel) { projectToDelete = nil }
            Button("Obriši trajno", role: .destructive) { deleteProject(project) }
        } message: { project in
            let entriesCount = project.tasks.flatMap(\.entries).count
            if entriesCount == 0 {
                Text("Jesi li siguran da želiš trajno obrisati projekt \"\(project.name)\"?")
            } else {
                Text("Jesi li siguran da želiš trajno obrisati projekt \"\(project.name)\"? Time će se trajno obrisati i svi zadaci te \(entriesCount) zabilježenih vremenskih zapisa.")
            }
        }
    }

    @ViewBuilder
    private func projectRowView(for project: Project) -> some View {
        ProjectSidebarRow(project: project)
            .tag(project)
            .contextMenu {
                Button(project.isArchived ? "Vrati iz arhive" : "Arhiviraj projekt") {
                    toggleArchiveProject(project)
                }
                Divider()
                Button("Obriši projekt", role: .destructive) {
                    projectToDelete = project
                }
            }
    }

    private func toggleArchiveProject(_ project: Project) {
        project.isArchived.toggle()
        if project.isArchived && !showArchivedProjects && selectedProject == project {
            selectedProject = nil
        }
        try? modelContext.save()
    }

    private func addSampleProject() {
        let colors = ["#007AFF", "#34C759", "#FF9500", "#AF52DE", "#FF2D55", "#5856D6"]
        let randomHex = colors[projects.count % colors.count]
        let newProject = Project(name: "Novi Projekt \(projects.count + 1)", hourlyRate: 45.0, currency: "EUR")
        newProject.colorHex = randomHex
        if case .client(let clientID) = selectedClientFilter,
           let matchedClient = clients.first(where: { $0.id == clientID }) {
            newProject.client = matchedClient
        }
        let defaultTask = WorkTask(name: "Opći rad")
        defaultTask.project = newProject
        newProject.tasks.append(defaultTask)
        modelContext.insert(newProject)
        try? modelContext.save()
        selectedProject = newProject
    }

    private func deleteProject(_ project: Project) {
        if selectedProject == project { selectedProject = nil }
        modelContext.delete(project)
        try? modelContext.save()
        projectToDelete = nil
    }
}

struct ProjectSidebarRow: View {
    let project: Project

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(Color(hex: project.colorHex))
                .frame(width: 10, height: 10)
            VStack(alignment: .leading) {
                HStack(spacing: 6) {
                    Text(project.name).font(.headline)
                    if project.isArchived {
                        Text("Arhiva")
                            .font(.caption2)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.secondary.opacity(0.2), in: Capsule())
                            .foregroundStyle(.secondary)
                    }
                }
                Text("\(project.hourlyRate, specifier: "%.2f") \(project.currency)/h")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .opacity(project.isArchived ? 0.65 : 1.0)
    }
}

struct ClientManagerSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    let clients: [Client]

    @State private var newClientName = ""
    @State private var errorMessage: String?
    @State private var showArchivedClients = false
    @State private var clientBeingEdited: Client?
    @State private var editedClientName = ""
    @State private var clientToDelete: Client?

    var filteredClients: [Client] {
        showArchivedClients ? clients : clients.filter { !$0.isArchived }
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Klijenti").font(.headline)
                Spacer()
                Toggle("Prikaži arhivirane", isOn: $showArchivedClients)
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    TextField("Naziv novog klijenta...", text: $newClientName)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: newClientName) { _, _ in errorMessage = nil }
                        .onSubmit { addClient() }
                    Button("Dodaj") { addClient() }
                        .disabled(newClientName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if let errorMessage {
                    Text(errorMessage).font(.caption).foregroundStyle(.red)
                }
            }

            List {
                if filteredClients.isEmpty {
                    Text(showArchivedClients ? "Nema dodanih klijenata." : "Nema aktivnih klijenata.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(filteredClients) { client in
                        HStack {
                            if clientBeingEdited == client {
                                TextField("Naziv klijenta", text: $editedClientName)
                                    .textFieldStyle(.roundedBorder)
                                    .onSubmit { saveEditedClient(client) }
                                Button { saveEditedClient(client) } label: {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                                }.buttonStyle(.borderless)
                                Button { clientBeingEdited = nil; errorMessage = nil } label: {
                                    Image(systemName: "xmark.circle").foregroundStyle(.secondary)
                                }.buttonStyle(.borderless)
                            } else {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(client.name)
                                        if client.isArchived {
                                            Text("Arhivirano")
                                                .font(.caption2)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 1)
                                                .background(.secondary.opacity(0.2), in: Capsule())
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    if !client.projects.isEmpty {
                                        Text("\(client.projects.count) \(client.projects.count == 1 ? "projekt" : "projekta")")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .opacity(client.isArchived ? 0.65 : 1.0)
                                Spacer()
                                Button {
                                    clientBeingEdited = client
                                    editedClientName = client.name
                                    errorMessage = nil
                                } label: { Image(systemName: "pencil") }.buttonStyle(.borderless)
                                Button {
                                    client.isArchived.toggle()
                                    try? modelContext.save()
                                } label: {
                                    Image(systemName: client.isArchived ? "tray.and.arrow.up" : "archivebox")
                                }.buttonStyle(.borderless)
                                Button(role: .destructive) { clientToDelete = client } label: {
                                    Image(systemName: "trash")
                                }.buttonStyle(.borderless)
                            }
                        }
                    }
                }
            }
            .frame(height: 220)

            HStack {
                Spacer()
                Button("Zatvori") { dismiss() }.buttonStyle(.borderedProminent)
            }
        }
        .padding()
        .frame(width: 430)
        .alert(
            "Brisanje klijenta",
            isPresented: Binding(get: { clientToDelete != nil }, set: { if !$0 { clientToDelete = nil } }),
            presenting: clientToDelete
        ) { client in
            Button("Odustani", role: .cancel) { clientToDelete = nil }
            Button("Obriši", role: .destructive) { deleteClient(client) }
        } message: { client in
            if client.projects.isEmpty {
                Text("Jesi li siguran da želiš obrisati klijenta \"\(client.name)\"?")
            } else {
                Text("Jesi li siguran da želiš obrisati klijenta \"\(client.name)\"? Povezani projekti (\(client.projects.count)) neće biti obrisani, već će ostati pod \"Bez klijenta\".")
            }
        }
    }

    private func clientExists(named name: String, excluding excludedClient: Client? = nil) -> Bool {
        clients.contains { existing in
            existing != excludedClient &&
            existing.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
    }

    private func addClient() {
        let trimmed = newClientName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        if clientExists(named: trimmed) {
            errorMessage = "Klijent pod nazivom \"\(trimmed)\" već postoji."
            return
        }
        let client = Client(name: trimmed)
        modelContext.insert(client)
        try? modelContext.save()
        newClientName = ""
        errorMessage = nil
    }

    private func saveEditedClient(_ client: Client) {
        let trimmed = editedClientName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            errorMessage = "Naziv klijenta ne može biti prazan."
            return
        }
        if clientExists(named: trimmed, excluding: client) {
            errorMessage = "Klijent pod nazivom \"\(trimmed)\" već postoji."
            return
        }
        client.name = trimmed
        try? modelContext.save()
        clientBeingEdited = nil
        errorMessage = nil
    }

    private func deleteClient(_ client: Client) {
        for project in client.projects { project.client = nil }
        modelContext.delete(client)
        try? modelContext.save()
        clientToDelete = nil
    }
}

struct ProjectDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var project: Project
    let clients: [Client]
    var activeEntry: TimeEntry?
    var onRequestDeleteProject: () -> Void

    @State private var selectedTab = 0
    @State private var isEditingProject = false
    @State private var isAddingTask = false
    @State private var taskBeingEdited: WorkTask?
    @State private var taskForManualEntry: WorkTask?
    @State private var entryBeingEdited: TimeEntry?

    let availableColors = ["#007AFF", "#34C759", "#FF9500", "#FF3B30", "#AF52DE", "#5856D6", "#00C7BE", "#8E8E93"]

    var completedEntries: [TimeEntry] {
        project.tasks.flatMap(\.entries).filter { $0.endTime != nil }
    }

    var totalSeconds: TimeInterval {
        completedEntries.reduce(0.0) { $0 + $1.duration }
    }

    var unbilledSeconds: TimeInterval {
        completedEntries.filter { !$0.isBilled }.reduce(0.0) { $0 + $1.duration }
    }

    var totalEarnings: Double {
        completedEntries.reduce(0.0) { $0 + calculateEarnings($1) }
    }

    var unbilledEarnings: Double {
        completedEntries.filter { !$0.isBilled }.reduce(0.0) { $0 + calculateEarnings($1) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center) {
                Circle()
                    .fill(Color(hex: project.colorHex))
                    .frame(width: 16, height: 16)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(project.name).font(.largeTitle.bold())
                        Button(action: { isEditingProject = true }) {
                            Image(systemName: "pencil")
                        }
                        .buttonStyle(.borderless)
                        .help("Uredi projekt, klijenta i boju")
                    }
                    
                    HStack(spacing: 6) {
                        if let clientId = project.client?.id,
                           let currentClient = clients.first(where: { $0.id == clientId }) {
                            Text(currentClient.name).fontWeight(.medium)
                            Text("•")
                        }
                        Text("Osnovna satnica: \(project.hourlyRate, specifier: "%.2f") \(project.currency)/h")
                    }
                    .foregroundStyle(.secondary)
                }
                
                Spacer()
                
                Menu {
                    Button("Izvezi PDF (samo nenaplaćeno)") {
                        PDFExporter.exportProjectReport(project: project, onlyUnbilled: true)
                    }
                    Button("Izvezi PDF (sve stavke)") {
                        PDFExporter.exportProjectReport(project: project, onlyUnbilled: false)
                    }
                    Divider()
                    Button("Izvezi CSV (samo nenaplaćeno)") {
                        CSVExporter.exportProjectCSV(project: project, onlyUnbilled: true)
                    }
                    Button("Izvezi CSV (sve stavke)") {
                        CSVExporter.exportProjectCSV(project: project, onlyUnbilled: false)
                    }
                    Divider()
                    Button("Označi sve kao naplaćeno") { markAllAsBilled() }
                        .disabled(unbilledSeconds == 0)
                } label: {
                    Label("Izvoz i naplata", systemImage: "doc.richtext")
                }
                .disabled(completedEntries.isEmpty)

                if let active = activeEntry {
                    Divider().frame(height: 36).padding(.horizontal, 4)
                    HStack(spacing: 12) {
                        VStack(alignment: .trailing) {
                            LiveTimerText(startTime: active.startTime)
                            Text(active.task?.name ?? "")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Button(action: { stopTimer(active) }) {
                            Label("Zaustavi", systemImage: "stop.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                    }
                }
            }
            .padding()
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))

            HStack(spacing: 12) {
                SummaryCard(
                    title: "Ukupno vrijeme",
                    value: formatDuration(totalSeconds),
                    subtitle: String(format: "%.2f h", totalSeconds / 3600.0)
                )
                SummaryCard(
                    title: "Za naplatu",
                    value: String(format: "%.2f %@", unbilledEarnings, project.currency),
                    subtitle: formatDuration(unbilledSeconds),
                    accentColor: .orange
                )
                SummaryCard(
                    title: "Ukupno odrađeno",
                    value: String(format: "%.2f %@", totalEarnings, project.currency),
                    subtitle: "\(completedEntries.count) zapisa",
                    accentColor: Color(hex: project.colorHex)
                )
            }

            HStack {
                Picker("", selection: $selectedTab) {
                    Text("Zadaci i zapisi").tag(0)
                    Text("Statistika").tag(1)
                }
                .pickerStyle(.segmented)
                .frame(width: 260)

                Spacer()

                if selectedTab == 0 {
                    Button(action: { isAddingTask = true }) {
                        Label("Novi zadatak", systemImage: "plus")
                    }
                }
            }

            if selectedTab == 1 {
                StatisticsView(project: project)
                Spacer()
            } else {
                List {
                    ForEach(project.tasks) { task in
                        Section(header: HStack(spacing: 8) {
                            Text(task.name).font(.headline)
                            
                            Text("\(task.effectiveHourlyRate, specifier: "%.2f") \(project.currency)/h")
                                .font(.caption)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    task.hourlyRate != nil ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.15),
                                    in: Capsule()
                                )
                                .foregroundStyle(task.hourlyRate != nil ? Color.accentColor : Color.secondary)

                            Button(action: { taskBeingEdited = task }) {
                                Image(systemName: "pencil")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                            .help("Uredi naziv i satnicu zadatka")

                            Spacer()

                            Button(action: { taskForManualEntry = task }) {
                                Label("Ručni unos", systemImage: "plus.circle")
                            }
                            .buttonStyle(.borderless)
                            .padding(.trailing, 8)

                            Button(action: { startTimer(for: task) }) {
                                Label("Pokreni", systemImage: "play.fill")
                            }
                            .disabled(activeEntry != nil)
                        }) {
                            let sortedEntries = task.entries.sorted(by: { $0.startTime > $1.startTime })
                            if sortedEntries.isEmpty {
                                Text("Nema zabilježenih sati")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(sortedEntries) { entry in
                                    HStack {
                                        if entry.endTime != nil {
                                            Button(action: { toggleBilled(entry) }) {
                                                Image(systemName: entry.isBilled ? "checkmark.circle.fill" : "circle")
                                                    .foregroundStyle(entry.isBilled ? .green : .secondary)
                                            }
                                            .buttonStyle(.borderless)
                                        }

                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Text(entry.startTime.formatted(date: .abbreviated, time: .shortened))
                                                    .foregroundStyle(entry.isBilled ? .secondary : .primary)

                                                if entry.endTime == nil {
                                                    Text("(u tijeku)")
                                                        .font(.caption)
                                                        .foregroundStyle(.green)
                                                } else if entry.isBilled {
                                                    Text("Naplaćeno")
                                                        .font(.caption2)
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 2)
                                                        .background(.green.opacity(0.15), in: Capsule())
                                                        .foregroundStyle(.green)
                                                }
                                            }

                                            if !entry.note.isEmpty {
                                                Text(entry.note)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }

                                        Spacer()

                                        if entry.endTime != nil {
                                            Button(action: { entryBeingEdited = entry }) {
                                                Image(systemName: "pencil")
                                                    .foregroundStyle(.secondary)
                                            }
                                            .buttonStyle(.borderless)
                                            .help("Uredi vrijeme i napomenu")

                                            Text(formatDuration(entry.duration))
                                                .font(.system(.body, design: .monospaced))
                                            Text("\(calculateEarnings(entry), specifier: "%.2f") \(project.currency)")
                                                .bold()
                                                .frame(width: 90, alignment: .trailing)
                                        } else {
                                            Text("Mjerenje...")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    .contextMenu {
                                        if entry.endTime != nil {
                                            Button("Uredi zapis") { entryBeingEdited = entry }
                                            Button(entry.isBilled ? "Označi kao nenaplaćeno" : "Označi kao naplaćeno") {
                                                toggleBilled(entry)
                                            }
                                        }
                                        Button("Obriši zapis", role: .destructive) {
                                            modelContext.delete(entry)
                                            try? modelContext.save()
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding()
        .sheet(isPresented: $isEditingProject) {
            VStack(spacing: 16) {
                Text("Postavke projekta").font(.headline)
                Form {
                    TextField("Naziv projekta:", text: $project.name)
                    Picker("Klijent:", selection: $project.client) {
                        Text("Bez klijenta").tag(nil as Client?)
                        ForEach(clients.filter { !$0.isArchived || $0 == project.client }) { client in
                            Text(client.name).tag(client as Client?)
                        }
                    }
                    TextField("Osnovna satnica:", value: $project.hourlyRate, format: .number)
                    TextField("Valuta:", text: $project.currency)
                    HStack {
                        Text("Boja:")
                        Spacer()
                        ForEach(availableColors, id: \.self) { hex in
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 22, height: 22)
                                .overlay(Circle().stroke(Color.primary, lineWidth: project.colorHex == hex ? 2.5 : 0))
                                .onTapGesture { project.colorHex = hex }
                        }
                    }
                    Toggle("Arhiviraj projekt", isOn: $project.isArchived)
                }
                .formStyle(.grouped)
                
                HStack {
                    Button("Obriši projekt", role: .destructive) {
                        isEditingProject = false
                        onRequestDeleteProject()
                    }
                    Spacer()
                    Button("Gotovo") {
                        try? modelContext.save()
                        isEditingProject = false
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding()
            .frame(width: 420, height: 370)
        }
        .sheet(isPresented: $isAddingTask) {
            TaskEditorSheet(project: project, task: nil)
        }
        .sheet(item: $taskBeingEdited) { task in
            TaskEditorSheet(project: project, task: task)
        }
        .sheet(item: $taskForManualEntry) { task in
            TimeEntryEditorSheet(task: task, entry: nil)
        }
        .sheet(item: $entryBeingEdited) { entry in
            TimeEntryEditorSheet(task: entry.task, entry: entry)
        }
    }

    private func toggleBilled(_ entry: TimeEntry) {
        entry.isBilled.toggle()
        try? modelContext.save()
    }

    private func markAllAsBilled() {
        for entry in completedEntries where !entry.isBilled {
            entry.isBilled = true
        }
        try? modelContext.save()
    }

    private func startTimer(for task: WorkTask) {
        let entry = TimeEntry(startTime: Date())
        entry.task = task
        modelContext.insert(entry)
        try? modelContext.save()
        NotificationManager.shared.scheduleRunningTimerReminder(
            taskName: task.name,
            projectName: project.name,
            afterHours: 2.0
        )
    }

    private func stopTimer(_ entry: TimeEntry) {
        entry.endTime = Date()
        try? modelContext.save()
        NotificationManager.shared.scheduleInactivityReminder(afterMinutes: 45.0)
    }

    private func calculateEarnings(_ entry: TimeEntry) -> Double {
        let rate = entry.task?.effectiveHourlyRate ?? project.hourlyRate
        return (entry.duration / 3600.0) * rate
    }

    private func formatDuration(_ interval: TimeInterval) -> String {
        let totalSeconds = Int(interval)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
    }
}

struct TaskEditorSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let project: Project
    let task: WorkTask?

    @State private var name: String
    @State private var useCustomRate: Bool
    @State private var customRate: Double
    @State private var showDeleteConfirmation = false

    init(project: Project, task: WorkTask?) {
        self.project = project
        self.task = task
        _name = State(initialValue: task?.name ?? "")
        _useCustomRate = State(initialValue: task?.hourlyRate != nil)
        _customRate = State(initialValue: task?.hourlyRate ?? project.hourlyRate)
    }

    var body: some View {
        VStack(spacing: 16) {
            Text(task == nil ? "Novi zadatak" : "Uredi zadatak").font(.headline)

            Form {
                TextField("Naziv zadatka:", text: $name)
                Toggle("Posebna satnica za ovaj zadatak", isOn: $useCustomRate)
                if useCustomRate {
                    TextField("Satnica (\(project.currency)/h):", value: $customRate, format: .number)
                } else {
                    HStack {
                        Text("Satnica:")
                        Spacer()
                        Text("Zadana za projekt (\(project.hourlyRate, specifier: "%.2f") \(project.currency)/h)")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                if task != nil {
                    Button("Obriši zadatak", role: .destructive) {
                        showDeleteConfirmation = true
                    }
                }
                Button("Odustani") { dismiss() }
                Spacer()
                Button(task == nil ? "Dodaj" : "Spremi") { saveTask() }
                    .buttonStyle(.borderedProminent)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding()
        .frame(width: 420, height: 270)
        .alert("Brisanje zadatka", isPresented: $showDeleteConfirmation) {
            Button("Odustani", role: .cancel) {}
            Button("Obriši trajno", role: .destructive) {
                deleteTask()
            }
        } message: {
            let count = task?.entries.count ?? 0
            if count == 0 {
                Text("Jesi li siguran da želiš obrisati zadatak \"\(task?.name ?? "")\"?")
            } else {
                Text("Jesi li siguran da želiš obrisati zadatak \"\(task?.name ?? "")\"? Time će se trajno obrisati i \(count) zabilježenih vremenskih zapisa.")
            }
        }
    }

    private func saveTask() {
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        let rateToSave: Double? = useCustomRate ? customRate : nil

        if let existingTask = task {
            existingTask.name = trimmedName
            existingTask.hourlyRate = rateToSave
        } else {
            let newTask = WorkTask(name: trimmedName, hourlyRate: rateToSave)
            modelContext.insert(newTask)
            newTask.project = project
            project.tasks.append(newTask)
        }
        try? modelContext.save()
        dismiss()
    }

    private func deleteTask() {
        guard let existingTask = task else { return }
        if let index = project.tasks.firstIndex(of: existingTask) {
            project.tasks.remove(at: index)
        }
        modelContext.delete(existingTask)
        try? modelContext.save()
        dismiss()
    }
}

struct TimeEntryEditorSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let task: WorkTask?
    let entry: TimeEntry?

    @State private var startTime: Date
    @State private var endTime: Date
    @State private var note: String

    init(task: WorkTask?, entry: TimeEntry?) {
        self.task = task
        self.entry = entry
        _startTime = State(initialValue: entry?.startTime ?? Date().addingTimeInterval(-3600))
        _endTime = State(initialValue: entry?.endTime ?? Date())
        _note = State(initialValue: entry?.note ?? "")
    }

    var isValidDuration: Bool { endTime > startTime }

    var body: some View {
        VStack(spacing: 16) {
            Text(entry == nil ? "Ručni unos sati" : "Uredi vremenski zapis").font(.headline)
            Form {
                DatePicker("Početak:", selection: $startTime)
                DatePicker("Kraj:", selection: $endTime)
                TextField("Napomena (opis posla):", text: $note)
            }
            .formStyle(.grouped)

            if !isValidDuration {
                Text("Vrijeme završetka mora biti nakon početka.")
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Button("Odustani") { dismiss() }
                Spacer()
                Button("Spremi") { saveEntry() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!isValidDuration)
            }
        }
        .padding()
        .frame(width: 400, height: 290)
    }

    private func saveEntry() {
        if let existing = entry {
            existing.startTime = startTime
            existing.endTime = endTime
            existing.note = note
        } else if let targetTask = task {
            let newEntry = TimeEntry(startTime: startTime, note: note)
            newEntry.endTime = endTime
            newEntry.task = targetTask
            modelContext.insert(newEntry)
        }
        try? modelContext.save()
        dismiss()
    }
}

struct SummaryCard: View {
    let title: String
    let value: String
    let subtitle: String
    var accentColor: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.bold()).foregroundStyle(accentColor)
            Text(subtitle).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
    }
}

//
//  ShowView.swift
//  AlarmDM
//
//  Created by Marko Stajic on 22.10.2024.
//

import SwiftUI

struct ShowView: View {
    @Environment(\.horizontalSizeClass) private var widthClass

    var body: some View {
        ShowListView()
            .navigationTitle(widthClass == .regular ? Text(verbatim: "") : Text("Emisije"))
            .navigationBarTitleDisplayMode(widthClass == .regular ? .inline : .automatic)
    }
}

/// The order is fixed in `Show.featured`; everything else falls under Arhiva,
/// with the unclassified bucket last.
///
/// Only shows this device is holding episodes for. The list used to be the
/// enum itself, which meant every show was listed whether or not anything
/// stood behind it - a row that opens an empty screen, and no way to tell a
/// show that has not been fetched yet from one whose key no longer matches
/// what the backend sends.
struct ShowListView: View {
    @Environment(\.horizontalSizeClass) private var widthClass

    @State private var featured: [Show] = Show.featured
    @State private var archived: [Show] = Show.archived

    var body: some View {
        List {
            if widthClass == .regular {
                Section {
                    Text("Emisije")
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                .listSectionSpacing(12)
            }

            Section {
                ForEach(featured, id: \.self) { show in
                    NavigationLink(destination: PodcastEpisodesView(show: show)) {
                        ShowRowView(show: show)
                    }
                }
            }

            if !archived.isEmpty {
                Section("Arhiva") {
                    ForEach(archived, id: \.self) { show in
                        NavigationLink(destination: PodcastEpisodesView(show: show)) {
                            ShowRowView(show: show)
                        }
                    }
                }
            }
        }
        .onAppear(perform: reload)
        // Episodes arriving - a first fetch, a pull to refresh, an import from
        // another device - can be what makes a show exist.
        .onReceive(PodcastRepository.shared.news) { _ in reload() }
    }

    private func reload() {
        let repository = PodcastRepository.shared
        repository.refreshFromStore()

        let held = repository.showsWithEpisodes(among: Show.featured)
        let heldArchive = repository.showsWithEpisodes(among: Show.archived)

        // Holding nothing at all is not the same as having no shows: it is a
        // device that has not fetched yet. Showing the whole list then is what
        // this screen has always done, and an empty screen on a cold start
        // would read as broken.
        guard !(held.isEmpty && heldArchive.isEmpty) else {
            featured = Show.featured
            archived = Show.archived
            return
        }

        featured = held
        archived = heldArchive
    }
}
struct ShowRowView: View {
    let show: Show

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            // Show Image
            Image(show.imageName)
                .resizable()
                .frame(width: 80, height: 80)
                .cornerRadius(10)
                .padding(.vertical, 8)
            
            // Text Content (Title and Description)
            VStack(alignment: .leading, spacing: 8) {
                Text(show.displayName)
                    .font(.headline)
                    .foregroundColor(Color("primaryText"))
                
                Text(show.description)
                    .font(.subheadline)
                    .foregroundColor(Color("secondaryText"))
                    .lineLimit(3)
            }
            
            Spacer() // Push content to the left
        }
        .padding(.vertical, 4)
    }
}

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
/// Only shows that have episodes, as the server counts them - see
/// ShowCatalog. The list used to be the enum itself, which meant every show
/// was listed whether or not anything stood behind it; the first attempt at
/// fixing that read the episode cache instead, which is only what has been
/// fetched, and hid every show that had not published recently.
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
        .onAppear {
            reload()
            // Cheap: the answer is cached at the server for half an hour, and
            // this is how a show that started publishing today turns up
            // without waiting for the app to be killed.
            ShowCatalog.shared.refresh()
        }
        .onReceive(ShowCatalog.shared.didChange) { _ in reload() }
    }

    private func reload() {
        featured = ShowCatalog.shared.shows(among: Show.featured)
        archived = ShowCatalog.shared.shows(among: Show.archived)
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

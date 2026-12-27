import SwiftUI
import PhotosUI

/// The gallery home (Paper page "02 · Discovery"). Compact FrameShift
/// wordmark with Resume Camera, `+` import and `⋯`; one merged favorites +
/// recent row; an Explore / Yours switch; composition chips; and a
/// 2-column photo grid. The switch and chips stay pinned while the quick row
/// scrolls away. Follows the system appearance (the camera is always dark).
struct GalleryHomeView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var importer = ReferencesViewModel()

    enum Source: Hashable { case explore, yours }

    @State private var source: Source = .explore
    @State private var filter: CompositionFilter = .all
    /// Yours keeps its own chip selection.
    @State private var yoursFilter: CompositionFilter = .all
    /// Explore's Women / Men toggle; nil = everyone.
    @State private var subject: SampleReferencePack.Subject?
    @State private var picks: [PhotosPickerItem] = []
    @State private var preview: PreviewRequest?
    @State private var removeCandidate: ReferencePhoto?
    @State private var shareImage: SessionViewerView.ShareImage?
    @State private var showSettings = false
    @State private var showHowTo = false
    @AppStorage(FirstUseTour.exploreDoneKey) private var exploreTourDone = false
    @AppStorage(Welcome.doneKey) private var welcomeDone = false
    @State private var tourStep: Int?
    /// Sideways page drag between Explore and Yours: how far the grid has
    /// moved, and whether this drag turned out to be horizontal.
    @State private var pageOffset: CGFloat = 0
    @State private var pageDragIsHorizontal: Bool?
    /// True only while the page drag is live. Unlike `onEnded`, a
    /// `@GestureState` also resets when the system *cancels* the drag (a
    /// tile's context-menu press, the scroll view taking the touch) — without
    /// it a cancelled drag left the scroll view disabled for good.
    @GestureState private var pageDragLive = false
    /// iOS 18+: the UIKit sideways pan (`HorizontalPagePan`) is live.
    @State private var pagePanLive = false
    @State private var isPaging = false
    /// A sideways drag that started on a tile must not also open it.
    @State private var suppressTileTap = false
    /// Where the grid sits in the scroll view, read without re-rendering.
    @State private var scrollMetrics = ScrollMetrics()
    /// How far the grid's top is scrolled under the pinned switch when a
    /// page starts; the incoming grid is pushed down by this much so it
    /// slides in from its top, right under the switch.
    @State private var incomingInset: CGFloat = 0
    @State private var viewportHeight: CGFloat = 0
    @State private var pinnedHeight: CGFloat = 0

    /// Plain reference box: updated every scroll frame without invalidating
    /// the view (only read when a page starts).
    private final class ScrollMetrics {
        var gridTop: CGFloat = 0
        var pinnedHeight: CGFloat = 0
        /// Grid rows hidden under the pinned switch (0 until it pins).
        var hiddenGridTop: CGFloat { max(0, pinnedHeight - gridTop) }
    }

    private static let scrollSpace = "galleryScroll"
    private static let gridTopID = "galleryGridTop"

    /// The photos the preview pages through, the one it opens on, and (for
    /// a fresh import) which one shows the preparing / added toast.
    struct PreviewRequest: Identifiable {
        let id = UUID()
        let ids: [UUID]
        let startID: UUID
        var importedID: UUID?
    }

    private let gridColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
    ]

    /// Resume Camera shows only while a capture session is active (D-4).
    private var hasActiveSession: Bool {
        !appState.sessionShots.isEmpty
    }

    private func gridPhotos(_ source: Source) -> [ReferencePhoto] {
        switch source {
        case .explore:
            return appState.curatedReferences
                .filter(filter.matches)
                .filter { photo in
                    guard let subject else { return true }
                    return photo.bundledAssetName.flatMap { CuratedCatalog.subject(for: $0) } == subject
                }
        case .yours:
            return appState.importedReferences.filter(activeFilter(.yours).matches)
        }
    }

    /// A Yours chip that no longer has photos (removed or retagged) falls back to All.
    private func activeFilter(_ source: Source) -> CompositionFilter {
        switch source {
        case .explore: return filter
        case .yours:   return availableFilters(.yours).contains(yoursFilter) ? yoursFilter : .all
        }
    }

    var body: some View {
        // Text scales with Dynamic Type up to the largest standard size;
        // fixed-height controls would clip at accessibility sizes (D-32).
        screen.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var screen: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                        quickRow
                        // Scrolling here pins the switch with the grid's
                        // first row right under it.
                        Color.clear.frame(height: 0).id(Self.gridTopID)
                        Section {
                            pagedGrid(proxy)
                        } header: {
                            pinnedControls(proxy)
                        }
                    }
                }
                .coordinateSpace(name: Self.scrollSpace)
                .scrollIndicators(.hidden)
                .scrollDisabled((pageDragLive || pagePanLive) && pageDragIsHorizontal == true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                    viewportHeight = $0
                }
            }
        }
        .background(Color(.systemBackground).ignoresSafeArea())
        .overlayPreferenceValue(TourAnchorKey.self) { anchors in
            TourOverlay(steps: FirstUseTour.explore, index: $tourStep, anchors: anchors) {
                exploreTourDone = true
            }
        }
        .task(id: tourTrigger) { await startTourIfNeeded() }
        // Tour step 1 is completed by tapping the spotlighted sample.
        .onChange(of: preview?.id) { _, id in
            if id != nil { appState.cameraWarmUpRequest += 1 }
            if id != nil, tourStep == 0 { tourStep = 1 }
        }
        .onChange(of: picks) { _, items in
            guard !items.isEmpty else { return }
            importer.importPhotos(items: items, into: appState) { id in
                source = .yours
                preview = PreviewRequest(
                    ids: appState.importedReferences.map(\.id),
                    startID: id,
                    importedID: id
                )
            }
            picks = []
        }
        .task(id: appState.hasFinishedRestoringReferences) {
            // Explore is the curated catalog: keep it whole. First launch
            // seeds it; this fills gaps for older libraries.
            guard appState.hasFinishedRestoringReferences,
                  !appState.missingBundledSampleNames.isEmpty
            else { return }
            appState.importBundledSamples()
        }
        .fullScreenCover(item: $preview) { request in
            ReferencePreviewView(request: request)
                .environmentObject(appState)
                // Transparent so Recreate can morph the photo onto the camera.
                .presentationBackground(.clear)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(appState)
        }
        .sheet(isPresented: $showHowTo) {
            NavigationStack {
                HowToUseView {
                    showHowTo = false
                    FirstUseTour.reset()
                }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showHowTo = false }
                    }
                }
            }
        }
        .sheet(item: $shareImage) { item in
            ActivityView(items: [item.image])
                .presentationDetents([.medium, .large])
        }
        .alert(
            "Remove Reference?",
            isPresented: Binding(
                get: { removeCandidate != nil },
                set: { if !$0 { removeCandidate = nil } }
            ),
            presenting: removeCandidate
        ) { photo in
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) {
                appState.removeReference(id: photo.id)
            }
        } message: { _ in
            Text("This removes it from FrameShift. The original photo stays in Photos.")
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 0) {
            Text("FrameShift")
                .font(.system(.title2, weight: .bold))
                .tracking(-0.77)
                .foregroundStyle(.primary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                if hasActiveSession {
                    headerButton(systemName: "camera", label: "Resume Camera") {
                        openCamera()
                    }
                }
                PhotosPicker(selection: $picks, maxSelectionCount: 10, matching: .images) {
                    headerGlyph("plus")
                }
                .tourAnchor(.exploreImport)
                .accessibilityLabel("Add Photo")
                Menu {
                    Button { showSettings = true } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                    Button { showHowTo = true } label: {
                        Label("How to Use", systemImage: "questionmark.circle")
                    }
                } label: {
                    headerGlyph("ellipsis")
                }
                .accessibilityLabel("More")
            }
            .tint(.primary)
        }
        .padding(.horizontal, 16)
        .frame(height: 56)
    }

    private func headerGlyph(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(.title3, weight: .regular))
            .foregroundStyle(.primary)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }

    private func headerButton(systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { headerGlyph(systemName) }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
    }

    // MARK: Quick access

    /// Favorites first, then recently used, each under its own small label
    /// so the two read as separate groups. Tapping goes straight to the
    /// camera (D-8): these are photos the user has already chosen.
    @ViewBuilder
    private var quickRow: some View {
        let quick = appState.quickAccessReferences
        let favorites = quick.filter(\.isFavorite)
        let recents = quick.filter { !$0.isFavorite }
        if !quick.isEmpty {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 20) {
                    if !favorites.isEmpty { quickGroup("Favorites", favorites) }
                    if !recents.isEmpty { quickGroup("Recents", recents) }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
            .padding(.top, 4)
            .padding(.bottom, 20)
            .transition(.opacity)
        }
    }

    private func quickGroup(_ title: String, _ photos: [ReferencePhoto]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(.footnote, weight: .medium))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 12) {
                ForEach(photos) { photo in quickTile(photo) }
            }
        }
    }

    private func quickTile(_ photo: ReferencePhoto) -> some View {
        // The tile's on-screen rect is where the Recreate morph takes off from.
        GeometryReader { geo in
            Button {
                recreate(photo, from: geo.frame(in: .global))
            } label: {
                thumbnail(photo, width: 62, height: 76)
                    .overlay(alignment: .bottomTrailing) {
                        if photo.isFavorite {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Color(hex: "#FF375F"))
                                .padding(4)
                                .background(Circle().fill(.white))
                                .padding(4)
                        }
                    }
            }
            .buttonStyle(.plain)
        }
        .frame(width: 62, height: 76)
        .transition(.scale(scale: 0.8).combined(with: .opacity))
        .onAppear { appState.ensureCutoutLoaded(for: photo.id) }
        .accessibilityLabel(photo.isFavorite ? "Favorite reference" : "Recent reference")
        .contextMenu { referenceActions(photo) } preview: { contextPreview(photo) }
    }

    // MARK: Pinned switch + chips

    private func pinnedControls(_ proxy: ScrollViewProxy) -> some View {
        VStack(spacing: 0) {
            SourceSwitch(selection: source, progress: pageProgress) { switchSource(to: $0, proxy: proxy) }
                .padding(.horizontal, 16)
            // Each page's chips cross-fade with the page drag. Yours folds
            // its row away (62pt → 20pt) while it has no categories yet, so
            // the grid never jumps at the end of a drag.
            let explore = 1 - pageProgress
            let yours = pageProgress
            let yoursHasChips = availableFilters(.yours).count > 1
            ZStack(alignment: .topLeading) {
                chips(.explore)
                    .opacity(max(0, explore * 1.6 - 0.6))
                    .allowsHitTesting(explore > 0.5)
                    .accessibilityHidden(explore < 0.5)
                if yoursHasChips {
                    chips(.yours)
                        .opacity(max(0, yours * 1.6 - 0.6))
                        .allowsHitTesting(yours > 0.5)
                        .accessibilityHidden(yours < 0.5)
                }
            }
            .frame(height: 20 + 42 * (explore + (yoursHasChips ? yours : 0)), alignment: .top)
            .clipped()
        }
        .padding(.top, appState.quickAccessReferences.isEmpty ? 8 : 0)
        .background(Color(.systemBackground))
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            scrollMetrics.pinnedHeight = height
            if abs(height - pinnedHeight) > 0.5 { pinnedHeight = height }
        }
    }

    /// Only categories that have at least one photo on that page.
    private func availableFilters(_ source: Source) -> [CompositionFilter] {
        let refs = source == .explore ? appState.curatedReferences : appState.importedReferences
        return CompositionFilter.allCases.filter { option in
            option == .all || refs.contains(where: option.matches)
        }
    }

    private func chips(_ source: Source) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                if source == .explore {
                    SubjectToggle(selection: $subject)
                    Divider().frame(height: 20)
                }
                ForEach(availableFilters(source), id: \.self) { option in
                    let selected = option == activeFilter(source)
                    Button {
                        withAnimation(.easeOut(duration: 0.15)) {
                            if source == .explore { filter = option } else { yoursFilter = option }
                        }
                    } label: {
                        Text(option.title)
                            .font(.system(.footnote, weight: .medium))
                            .foregroundStyle(selected ? Color(.systemBackground) : Color.primary)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(
                                Capsule().fill(selected ? Color.primary : Color(.systemGray6))
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: Grid

    /// The current grid follows a sideways drag, with the other source's grid
    /// riding alongside; past a third of the width (or a flick) it pages.
    ///
    /// When the grid is scrolled under the pinned switch, the incoming grid
    /// starts at its own top (just under the switch) rather than at the
    /// outgoing grid's scroll depth, and the scroll view is moved to match
    /// once the page lands, so nothing jumps.
    private func pagedGrid(_ proxy: ScrollViewProxy) -> some View {
        let width = UIScreen.main.bounds.width
        let other: Source = source == .explore ? .yours : .explore
        let otherSide: CGFloat = source == .explore ? 1 : -1
        // Short grids (an empty Yours) still take the swipe below them, and
        // any grid can fill the screen under the pinned switch, so landing
        // a page at its top never runs past the end of the content.
        let minHeight = max(UIScreen.main.bounds.height * 0.6, viewportHeight - pinnedHeight)
        return grid(source, isMain: true)
            .frame(minHeight: minHeight, alignment: .top)
            .contentShape(Rectangle())
            .onGeometryChange(for: CGFloat.self) {
                $0.frame(in: .named(Self.scrollSpace)).minY
            } action: {
                scrollMetrics.gridTop = $0
            }
            .offset(x: pageOffset)
            .overlay(alignment: .top) {
                if pageOffset != 0 {
                    grid(other, isMain: false)
                        // Padding, not offset, so its lazy rows load for
                        // where it's actually drawn.
                        .padding(.top, incomingInset)
                        .offset(x: pageOffset + otherSide * width)
                        .allowsHitTesting(false)
                }
            }
            .modifier(pageSwipe(width: width, proxy: proxy))
    }

    /// iOS 18+: a UIKit pan that only *begins* for a sideways motion, so a
    /// vertical drag that starts on a tile goes straight to the scroll view.
    /// (A SwiftUI `DragGesture` here, even as a simultaneous gesture, won the
    /// touch over the scroll view whenever it landed on a tile, and the grid
    /// only scrolled from the gaps or while it was still moving.)
    /// iOS 17 keeps the SwiftUI drag.
    private func pageSwipe(width: CGFloat, proxy: ScrollViewProxy) -> PageSwipeModifier<some Gesture> {
        PageSwipeModifier(
            isEnabled: tourStep == nil,
            legacyDrag: pageDrag(width: width, proxy: proxy),
            legacyDragLive: pageDragLive,
            onBegan: {
                pagePanLive = true
                if !isPaging {
                    pageDragIsHorizontal = true
                    incomingInset = scrollMetrics.hiddenGridTop
                }
            },
            onChanged: { pageDragChanged($0) },
            onEnded: { translation, predicted in
                pageDragEnded(translation: translation, predicted: predicted, width: width, proxy: proxy)
                pagePanLive = false
                finishPageDrag()
            },
            onCancelled: {
                pagePanLive = false
                finishPageDrag()
            },
            onLegacyDragFinished: { finishPageDrag() }
        )
    }

    /// 0 = Explore, 1 = Yours; drives the switch's thumb during a drag.
    private var pageProgress: CGFloat {
        let width = UIScreen.main.bounds.width
        let base: CGFloat = source == .explore ? 0 : 1
        return min(max(base - pageOffset / width, 0), 1)
    }

    private func pageDrag(width: CGFloat, proxy: ScrollViewProxy) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($pageDragLive) { _, live, _ in live = true }
            .onChanged { pageDragChanged($0.translation) }
            .onEnded { value in
                // Cleanup (axis, tap suppression) runs in `finishPageDrag`,
                // which also covers cancelled drags.
                pageDragEnded(translation: value.translation, predicted: value.predictedEndTranslation, width: width, proxy: proxy)
            }
    }

    private func pageDragChanged(_ t: CGSize) {
        guard !isPaging else { return }
        if pageDragIsHorizontal == nil {
            pageDragIsHorizontal = abs(t.width) > abs(t.height) * 1.3
            if pageDragIsHorizontal == true { incomingInset = scrollMetrics.hiddenGridTop }
        }
        guard pageDragIsHorizontal == true else { return }
        suppressTileTap = true
        // Nothing beyond Explore (left) or Yours (right): resist.
        let outward = (source == .explore && t.width > 0) || (source == .yours && t.width < 0)
        pageOffset = outward ? t.width * 0.2 : t.width
    }

    private func pageDragEnded(translation: CGSize, predicted: CGSize, width: CGFloat, proxy: ScrollViewProxy) {
        guard pageDragIsHorizontal == true, !isPaging else { return }
        let travel = translation.width
        let flick = predicted.width
        if source == .explore, travel < -width * 0.3 || flick < -width * 0.6 {
            switchSource(to: .yours, proxy: proxy)
        } else if source == .yours, travel > width * 0.3 || flick > width * 0.6 {
            switchSource(to: .explore, proxy: proxy)
        } else {
            withAnimation(.spring(duration: 0.3, bounce: 0)) { pageOffset = 0 }
        }
    }

    /// Runs when the page drag ends *or is cancelled*: clears the axis lock,
    /// settles a half-dragged grid back, and re-arms tile taps.
    private func finishPageDrag() {
        pageDragIsHorizontal = nil
        if !isPaging, pageOffset != 0 {
            withAnimation(.spring(duration: 0.3, bounce: 0)) { pageOffset = 0 }
        }
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            if !pageDragLive, !pagePanLive { suppressTileTap = false }
        }
    }

    /// Slides the current grid out and the other in (tap or drag), then
    /// swaps which one is "current" with nothing visibly changing.
    private func switchSource(to target: Source, proxy: ScrollViewProxy) {
        guard target != source, !isPaging else { return }
        let width = UIScreen.main.bounds.width
        isPaging = true
        if pageOffset == 0 {
            // Tap: start from rest with the neighbour just off-screen.
            incomingInset = scrollMetrics.hiddenGridTop
            pageOffset = target == .yours ? -0.001 : 0.001
        }
        let landsAtTop = incomingInset > 0
        withAnimation(.spring(duration: 0.32, bounce: 0)) {
            pageOffset = target == .yours ? -width : width
        } completion: {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                source = target
                pageOffset = 0
                // The incoming grid was drawn from its top under the
                // switch; scroll so the real one sits exactly there.
                if landsAtTop { proxy.scrollTo(Self.gridTopID, anchor: .top) }
            }
            incomingInset = 0
            isPaging = false
        }
    }

    @ViewBuilder
    private func grid(_ source: Source, isMain: Bool) -> some View {
        let photos = gridPhotos(source)
        if photos.isEmpty {
            emptyState(source)
        } else {
            LazyVGrid(columns: gridColumns, spacing: 12) {
                ForEach(photos) { photo in
                    Button {
                        guard !suppressTileTap, !isPaging else { return }
                        preview = PreviewRequest(ids: photos.map(\.id), startID: photo.id)
                    } label: {
                        GalleryReferenceTile(photo: photo)
                    }
                    .buttonStyle(.plain)
                    .overlay(alignment: .topTrailing) { favoriteButton(photo) }
                    .modifier(FirstTileAnchor(isFirst: isMain && photo.id == photos.first?.id && source == .explore))
                    .contextMenu { referenceActions(photo) } preview: { contextPreview(photo) }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
    }

    @ViewBuilder
    private func emptyState(_ source: Source) -> some View {
        switch source {
        case .explore:
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.top, 120)
        case .yours:
            VStack(spacing: 0) {
                Text("No imported references")
                    .font(.system(.title3, weight: .bold))
                    .foregroundStyle(.primary)
                PhotosPicker(selection: $picks, maxSelectionCount: 10, matching: .images) {
                    Label("Add Photo", systemImage: "plus")
                        .font(.system(.callout, weight: .semibold))
                        .foregroundStyle(Color(.systemBackground))
                        .padding(.horizontal, 26)
                        .frame(height: 50)
                        .background(Capsule().fill(Color.primary))
                }
                .padding(.top, 18)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 170)
        }
    }

    /// Empty heart on every tile; tap to favorite (joins the quick row).
    private func favoriteButton(_ photo: ReferencePhoto) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.smooth(duration: 0.3)) {
                appState.setReferenceFavorite(id: photo.id, isFavorite: !photo.isFavorite)
            }
        } label: {
            Image(systemName: photo.isFavorite ? "heart.fill" : "heart")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(photo.isFavorite ? Color(hex: "#FF375F") : .white)
                .shadow(color: .black.opacity(0.4), radius: 3)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(2)
        .accessibilityLabel(photo.isFavorite ? "Remove from Favorites" : "Add to Favorites")
    }

    // MARK: Context menu

    @ViewBuilder
    private func referenceActions(_ photo: ReferencePhoto) -> some View {
        Button {
            appState.setReferenceFavorite(id: photo.id, isFavorite: !photo.isFavorite)
        } label: {
            Label(photo.isFavorite ? "Unfavorite" : "Favorite",
                  systemImage: photo.isFavorite ? "heart.slash" : "heart")
        }
        // A plain button: ShareLink builds its transferable up front, which
        // made the first long-press slow to open.
        Button {
            shareImage = SessionViewerView.ShareImage(image: photo.image)
        } label: {
            Label("Share", systemImage: "square.and.arrow.up")
        }
        if !photo.isCurated {
            categoriesMenu(photo)
            Button(role: .destructive) {
                removeCandidate = photo
            } label: {
                Label("Remove", systemImage: "trash")
            }
        }
    }

    /// Imports: tick categories on or off. Starts from the automatic ones;
    /// matching them again (or Use Automatic) goes back to automatic.
    private func categoriesMenu(_ photo: ReferencePhoto) -> some View {
        let current = photo.categories
        let automatic = CompositionFilter.automatic(for: photo.spec)
        return Menu {
            ForEach(CompositionFilter.taggable, id: \.self) { option in
                Button {
                    var updated = current
                    if updated.contains(option) { updated.remove(option) } else { updated.insert(option) }
                    appState.setReferenceCategories(id: photo.id, categories: updated == automatic ? nil : updated)
                } label: {
                    if current.contains(option) {
                        Label(option.title, systemImage: "checkmark")
                    } else {
                        Text(option.title)
                    }
                }
            }
            if photo.userCategories != nil {
                Divider()
                Button {
                    appState.setReferenceCategories(id: photo.id, categories: nil)
                } label: {
                    Label("Use Automatic", systemImage: "arrow.uturn.backward")
                }
            }
        } label: {
            Label("Categories", systemImage: "tag")
        }
    }

    private func contextPreview(_ photo: ReferencePhoto) -> some View {
        Image(uiImage: photo.image)
            .resizable()
            .scaledToFit()
            .frame(maxWidth: 300, maxHeight: 420)
    }

    private func thumbnail(_ photo: ReferencePhoto, width: CGFloat, height: CGFloat) -> some View {
        Image(uiImage: photo.image)
            .resizable()
            .scaledToFill()
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .contentShape(RoundedRectangle(cornerRadius: 8))
    }

    // MARK: Tour

    private var tourTrigger: String {
        "\(exploreTourDone)-\(welcomeDone)-\(appState.curatedReferences.isEmpty)-\(appState.selectedTab == .references)"
    }

    /// Explore tour: first time the curated grid is on screen (or after
    /// Replay Tutorial).
    private func startTourIfNeeded() async {
        guard !exploreTourDone, welcomeDone, tourStep == nil,
              appState.selectedTab == .references,
              !appState.curatedReferences.isEmpty else { return }
        try? await Task.sleep(for: .milliseconds(600))
        guard !Task.isCancelled, !exploreTourDone else { return }
        source = .explore
        filter = .all
        subject = nil
        tourStep = 0
    }

    // MARK: Actions

    private func recreate(_ id: UUID) {
        appState.useReference(id: id)
        openCamera()
    }

    /// Quick row: the tile flies into the camera (`RecreateMorphView`).
    private func recreate(_ photo: ReferencePhoto, from tile: CGRect) {
        guard !appState.viewfinderFrame.isEmpty else {
            recreate(photo.id)
            return
        }
        appState.useReference(id: photo.id)
        appState.morphReferenceID = photo.id
        appState.recreateMorph = RecreateMorphRequest(
            referenceID: photo.id, image: photo.image, from: tile
        )
        openCamera()
    }

    private func openCamera() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) {
            appState.selectedTab = .camera
        }
    }
}

// MARK: - Explore / Yours switch

/// Segmented control drawn to the Paper spec (36pt, r9, 3pt inset thumb) —
/// the system segmented control can't take these metrics.
private struct SourceSwitch: View {
    let selection: GalleryHomeView.Source
    /// 0 = Explore, 1 = Yours; follows the grid during a page drag.
    let progress: CGFloat
    let onSelect: (GalleryHomeView.Source) -> Void

    private static let thumbFill = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark ? .systemGray4 : .white
    })

    var body: some View {
        GeometryReader { geo in
            let segment = geo.size.width / 2
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 7)
                    .fill(Self.thumbFill)
                    .shadow(color: .black.opacity(0.06), radius: 2, y: 1)
                    .frame(width: segment)
                    .offset(x: progress * segment)
                HStack(spacing: 0) {
                    segmentButton("Explore", .explore, emphasis: 1 - yoursEmphasis)
                    segmentButton("Yours", .yours, emphasis: yoursEmphasis)
                }
            }
        }
        .padding(3)
        .frame(height: 36)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color(.systemGray6)))
    }

    /// 0 = Explore emphasized, 1 = Yours; eases across the middle of the
    /// thumb's travel so both labels change weight the same way.
    private var yoursEmphasis: CGFloat {
        let x = min(max((progress - 0.25) / 0.5, 0), 1)
        return x * x * (3 - 2 * x)
    }

    /// Font weight can't animate, so a regular and a bold copy cross-fade
    /// (centered, so the wider bold grows evenly from the middle).
    private func segmentButton(_ title: String, _ value: GalleryHomeView.Source, emphasis: CGFloat) -> some View {
        Button {
            onSelect(value)
        } label: {
            ZStack {
                Text(title)
                    .font(.system(.subheadline, weight: .regular))
                    .foregroundStyle(Color.secondary)
                    .opacity(1 - emphasis)
                Text(title)
                    .font(.system(.subheadline, weight: .bold))
                    .foregroundStyle(Color.primary)
                    .opacity(emphasis)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selection == value ? .isSelected : [])
    }
}

// MARK: - Women / Men toggle

/// Two chips that act as one toggle: tap Women or Men to narrow Explore,
/// tap the selected one again to show everyone.
private struct SubjectToggle: View {
    @Binding var selection: SampleReferencePack.Subject?

    var body: some View {
        HStack(spacing: 8) {
            chip("Women", .women)
            chip("Men", .men)
        }
    }

    private func chip(_ title: String, _ value: SampleReferencePack.Subject) -> some View {
        let selected = selection == value
        return Button {
            withAnimation(.easeOut(duration: 0.15)) {
                selection = selected ? nil : value
            }
        } label: {
            Text(title)
                .font(.system(.footnote, weight: .medium))
                .foregroundStyle(selected ? Color(.systemBackground) : Color.primary)
                .padding(.horizontal, 14)
                .frame(height: 34)
                .background(Capsule().fill(selected ? Color.primary : Color(.systemGray6)))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Page swipe

/// Installs the Explore / Yours swipe: `HorizontalPagePan` on iOS 18+, the
/// SwiftUI drag (simultaneous with the scroll view) on iOS 17.
struct PageSwipeModifier<LegacyDrag: Gesture>: ViewModifier {
    let isEnabled: Bool
    let legacyDrag: LegacyDrag
    let legacyDragLive: Bool
    let onBegan: () -> Void
    let onChanged: (CGSize) -> Void
    let onEnded: (_ translation: CGSize, _ predicted: CGSize) -> Void
    let onCancelled: () -> Void
    let onLegacyDragFinished: () -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.gesture(HorizontalPagePan(
                isEnabled: isEnabled,
                onBegan: onBegan,
                onChanged: onChanged,
                onEnded: onEnded,
                onCancelled: onCancelled
            ))
        } else {
            content
                .simultaneousGesture(legacyDrag, including: isEnabled ? .all : .subviews)
                .onChange(of: legacyDragLive) { _, live in
                    guard !live else { return }
                    onLegacyDragFinished()
                }
        }
    }
}

/// A pan that fails at once unless the touch is moving sideways, and runs
/// alongside the scroll view's own pan. When it begins it cancels the
/// touch for the tile underneath (no tap, no context menu).
@available(iOS 18.0, *)
struct HorizontalPagePan: UIGestureRecognizerRepresentable {
    var isEnabled: Bool
    var onBegan: () -> Void
    var onChanged: (CGSize) -> Void
    var onEnded: (_ translation: CGSize, _ predicted: CGSize) -> Void
    var onCancelled: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        pan.isEnabled = isEnabled
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        recognizer.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let t = recognizer.translation(in: recognizer.view)
        let translation = CGSize(width: t.x, height: t.y)
        switch recognizer.state {
        case .began:
            onBegan()
            onChanged(translation)
        case .changed:
            onChanged(translation)
        case .ended:
            // Roughly where a flick would carry on to (as `predictedEndTranslation`).
            let v = recognizer.velocity(in: recognizer.view)
            onEnded(translation, CGSize(width: t.x + v.x * 0.25, height: t.y + v.y * 0.25))
        case .cancelled, .failed:
            onCancelled()
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            var motion = pan.velocity(in: pan.view)
            if motion == .zero { motion = pan.translation(in: pan.view) }
            return abs(motion.x) > abs(motion.y) * 1.3
        }

        func gestureRecognizer(
            _ recognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}

// MARK: - Grid tile

/// 173×228 r8 photo tile; imports show analysis state. The favorite heart
/// is a separate button laid over it by the grid.
struct GalleryReferenceTile: View {
    let photo: ReferencePhoto

    private var isAnalyzing: Bool { photo.spec == nil && !photo.analysisFailed }

    var body: some View {
        Color(.systemGray6)
            .aspectRatio(173.0 / 228.0, contentMode: .fit)
            .overlay {
                Image(uiImage: photo.image)
                    .resizable()
                    .scaledToFill()
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .contentShape(RoundedRectangle(cornerRadius: 8))
            .overlay {
                if isAnalyzing && !photo.isCurated {
                    ProgressView()
                        .tint(.white)
                        .frame(width: 34, height: 34)
                        .background(.ultraThinMaterial, in: Circle())
                }
            }
            .overlay(alignment: .bottomLeading) {
                // Curated photos are vetted; only imports can fail analysis.
                if photo.analysisFailed && !photo.isCurated {
                    Label("No person found", systemImage: "person.fill.questionmark")
                        .font(.system(.caption, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Color.coachPill, in: Capsule())
                        .padding(8)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(photo.isCurated ? "Curated reference" : "Your reference")
    }
}

private struct FirstTileAnchor: ViewModifier {
    let isFirst: Bool
    func body(content: Content) -> some View {
        if isFirst {
            content.tourAnchor(.exploreFirstTile)
        } else {
            content
        }
    }
}

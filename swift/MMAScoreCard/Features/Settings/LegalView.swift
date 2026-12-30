import SwiftUI

/// About, privacy policy and terms of use.
struct LegalView: View {
  enum Kind { case about, privacy, terms }
  let kind: Kind

  private var version: String {
    let i = Bundle.main.infoDictionary
    return "\(i?["CFBundleShortVersionString"] as? String ?? "?") (\(i?["CFBundleVersion"] as? String ?? "?"))"
  }

  var body: some View {
    List {
      switch kind {
      case .about:
        Section {
          VStack(spacing: 10) {
            Image("AppIconImage").resizable().frame(width: 84, height: 84).clipShape(.rect(cornerRadius: 19))
            Text(L("appTitle")).font(.title2.bold())
            Text(L("settingsAboutTagline")).foregroundStyle(.secondary)
          }
          .frame(maxWidth: .infinity)
          .listRowBackground(Color.clear)
        }
        Section {
          LabeledContent(L("settingsAboutVersionLabel"), value: version)
        }
        Section(L("settingsAboutFeaturesHeading")) {
          Label(L("settingsAboutBulletEvents"), systemImage: "calendar")
          Label(L("settingsAboutBulletFightCards"), systemImage: "figure.boxing")
          Label(L("settingsAboutBulletFighters"), systemImage: "person.text.rectangle")
        }
        Section(L("settingsAboutDataHeading")) { Text(L("settingsAboutDataBody")) }
        Section(L("settingsAboutDeveloperHeading")) {
          DeveloperCard()
          DeveloperLink(L("settingsAboutDeveloperGithub"), image: "brand-github", url: "https://github.com/danny270793")
          DeveloperLink(L("settingsAboutDeveloperYoutube"), image: "brand-youtube", url: "https://www.youtube.com/channel/UC5MAQWU2s2VESTXaUo-ysgg")
          DeveloperLink(L("settingsAboutDeveloperLinkedin"), image: "brand-linkedin", url: "https://www.linkedin.com/in/danny270793/")
          DeveloperLink(L("settingsAboutDeveloperWebsite"), systemImage: "globe", url: "https://danny270793.github.io/")
        }
      case .privacy:
        Section { Text(L("settingsPrivacyTagline")).foregroundStyle(.secondary) }
        block("settingsPrivacyDataTitle", "settingsPrivacyDataBody")
        block("settingsPrivacyInfraTitle", "settingsPrivacyInfraBody")
        block("settingsPrivacySharingTitle", "settingsPrivacySharingBody")
        block("settingsPrivacyNoticeTitle", "settingsPrivacyNoticeBody")
      case .terms:
        Section { Text(L("settingsTermsTagline")).foregroundStyle(.secondary) }
        block("settingsTermsAcceptanceTitle", "settingsTermsAcceptanceBody")
        block("settingsTermsNoAccountTitle", "settingsTermsNoAccountBody")
        block("settingsTermsDisclaimerTitle", "settingsTermsDisclaimerBody")
        block("settingsTermsLiabilityTitle", "settingsTermsLiabilityBody")
        block("settingsTermsResponsibilitiesTitle", "settingsTermsResponsibilitiesBody")
        block("settingsTermsNoticeTitle", "settingsTermsNoticeBody")
      }
    }
    .navigationTitle(L(kind == .about ? "settingsAboutApp" : kind == .privacy ? "settingsPrivacyPolicy" : "settingsTermsOfUse"))
  }

  private func block(_ title: String, _ body: String) -> some View {
    Section(L(title)) { Text(L(body)).textSelection(.enabled) }
  }
}

private struct DeveloperCard: View {
  var body: some View {
    HStack(spacing: 16) {
      AsyncImage(url: URL(string: "https://danny270793.github.io/astro/profile.BnB2PHPK_1xtFya.webp")) { image in
        image.resizable().scaledToFill()
      } placeholder: {
        Color.secondary.opacity(0.2)
      }
      .frame(width: 64, height: 64)
      .clipShape(Circle())
      VStack(alignment: .leading, spacing: 2) {
        Text("Danny Vaca").font(.headline)
        Link("danny270793@icloud.com", destination: URL(string: "mailto:danny270793@icloud.com")!)
          .font(.subheadline)
      }
    }
    .padding(.vertical, 4)
  }
}

private struct DeveloperLink: View {
  enum Icon {
    case asset(String)
    case system(String)
  }

  let title: String
  let icon: Icon
  let url: URL

  init(_ title: String, image: String, url: String) {
    self.title = title
    self.icon = .asset(image)
    self.url = URL(string: url)!
  }

  init(_ title: String, systemImage: String, url: String) {
    self.title = title
    self.icon = .system(systemImage)
    self.url = URL(string: url)!
  }

  var body: some View {
    Link(destination: url) {
      switch icon {
      case .asset(let name):
        Label { Text(title) } icon: { Image(name) }
      case .system(let name):
        Label(title, systemImage: name)
      }
    }
  }
}

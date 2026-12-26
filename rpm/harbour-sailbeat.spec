Name:       harbour-sailbeat
Version:    1.1.4
Release:    1
Summary:    Native YouTube Music client for Sailfish OS
License:    GPLv3
Group:      Applications/Multimedia
BuildArch:  noarch

%define debug_package %{nil}
%define __spec_install_post %{nil}

Requires:   sailfishsilica-qt5
Requires:   libsailfishapp-launcher
Requires:   pyotherside-qml-plugin-python3-qt5
Requires:   qt5-qtdeclarative-import-multimedia
Requires:   amber-qml-plugin-mpris
Requires:   python3-sqlite

%description
SailBeat is an unofficial, native Sailfish OS YouTube Music client featuring
Home/Explore browsing, filtered search with suggestions, album/artist/playlist
pages, Auto-Radio queues, track lyrics, offline favorites caching, live cover
actions, and lockscreen/Bluetooth MPRIS controls.

%install
rm -rf %{buildroot}
mkdir -p %{buildroot}/usr/share/harbour-sailbeat/qml
mkdir -p %{buildroot}/usr/share/harbour-sailbeat/python
mkdir -p %{buildroot}/usr/share/applications
mkdir -p %{buildroot}/usr/share/icons/hicolor

cp -r %{_sourcedir}/qml/* %{buildroot}/usr/share/harbour-sailbeat/qml/
cp -r %{_sourcedir}/python/* %{buildroot}/usr/share/harbour-sailbeat/python/
install -m 644 %{_sourcedir}/harbour-sailbeat.desktop %{buildroot}/usr/share/applications/
cp -r %{_sourcedir}/icons/hicolor/* %{buildroot}/usr/share/icons/hicolor/

%files
%defattr(-,root,root,-)
/usr/share/harbour-sailbeat
/usr/share/applications/harbour-sailbeat.desktop
/usr/share/icons/hicolor/*/apps/harbour-sailbeat.png

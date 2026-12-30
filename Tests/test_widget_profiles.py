"""Regression checks for widget signing and backend compatibility."""
import unittest
from pathlib import Path
R=Path(__file__).resolve().parents[1]
class WidgetProfilesTest(unittest.TestCase):
    def test_shared_group(self):
        s=(R/"Shared/WidgetSharedStore.swift").read_text()
        for path in ("App/RJLove.entitlements","WidgetExtension/RJLoveWidgets.entitlements","App/Info.plist","WidgetExtension/Info.plist"):
            self.assertIn("group.de.rj.love",(R/path).read_text(),path)
        self.assertIn('"group.de.rj.love"',s)
        self.assertIn("containerURL(forSecurityApplicationGroupIdentifier: candidate)",s)
    def test_existing_server(self):
        s=(R/"App/VersionCompatibility.swift").read_text()
        self.assertIn('minimumServer = "10.0.0"',s)
        self.assertIn("protocolVersion = 5",s)
        b=(R/"App/BackgroundDeliveryService.swift").read_text()
        self.assertIn("api.bootstrap()",b)
        self.assertIn("CommandDeliveryProcessor.shared.process",b)
    def test_widget_extension(self):
        s=(R/"WidgetExtension/RJLoveWidgets.swift").read_text()
        self.assertIn("WidgetSharedStore.loadSnapshot()",s)
if __name__=="__main__":
    unittest.main()

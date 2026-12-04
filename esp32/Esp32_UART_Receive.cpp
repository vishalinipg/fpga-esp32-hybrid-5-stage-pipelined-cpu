#include <Arduino.h>
#include <ArduinoJson.h>
#include <HardwareSerial.h>
#include <WiFi.h>
#include <WebServer.h>

// UART configuration for FPGA communication
#define FPGA_RX_PIN 16  // ESP32 RX connected to FPGA TX
#define FPGA_BAUD 115200

HardwareSerial FPGASerial(2);  // Use UART2 for FPGA

// WiFi AP credentials
const char* ssid = "FPGA_MONITOR";
const char* password = "12345678";

WebServer server(80);

// Globals for storing the most recent parsed values
float current_cpi = 0.0;
uint32_t current_branchMispred = 0;
uint32_t current_totalInstr = 0;
uint32_t current_totalBranch = 0;
float current_mispredRate = 0.0;

// History buffers
float cpi_history[30];
float mispred_rate_history[30];
int history_index = 0;

// Function prototypes
void receiveFPGAData();
float fixedToFloat(uint32_t fixed_point);

void setup() {
  Serial.begin(115200);
  FPGASerial.begin(FPGA_BAUD, SERIAL_8N1, FPGA_RX_PIN, FPGA_TX_PIN);
  for (int i = 0; i < 30; i++) {
    cpi_history[i] = 0.0;
    mispred_rate_history[i] = 0.0;
  }

  WiFi.mode(WIFI_AP);
  WiFi.softAP(ssid, password);
  Serial.print("AP IP address: ");
  Serial.println(WiFi.softAPIP());

  // Add CORS header for all endpoints!
  server.on("/", []() {
    server.sendHeader("Access-Control-Allow-Origin", "*");
    server.send(200, "text/plain", "ESP32 FPGA Performance Monitor\nVisit /metrics for data.");
  });

  server.on("/metrics", HTTP_GET, []() {
    StaticJsonDocument<2048> doc;
    doc["cpi"] = current_cpi;
    doc["branchMispredictions"] = current_branchMispred;
    doc["totalInstructions"] = current_totalInstr;
    doc["totalBranchInstructions"] = current_totalBranch;
    doc["mispredictionRate"] = current_mispredRate;
    JsonObject history = doc.createNestedObject("history");
    JsonArray cpi_array = history.createNestedArray("cpi");
    JsonArray mispred_array = history.createNestedArray("mispredictionRate");
    for (int i = 0; i < 30; i++) {
      cpi_array.add(cpi_history[i]);
      mispred_array.add(mispred_rate_history[i]);
    }
    String output;
    serializeJson(doc, output);
    server.sendHeader("Access-Control-Allow-Origin", "*");  // << CORS header here!
    server.send(200, "application/json", output);
  });

  server.on("/cmd", HTTP_GET, []() {
    server.sendHeader("Access-Control-Allow-Origin", "*");
    server.send(200, "text/plain", "OK");
  });

  server.begin();
  Serial.println("HTTP server started");
  Serial.println("ESP32 FPGA Performance Monitor Started");
}

void loop() {
  receiveFPGAData();
  server.handleClient();
  delay(10);
}

void receiveFPGAData() {
  static uint8_t packet[23];
  static uint8_t packet_index = 0;
  static bool receiving = false;

  while (FPGASerial.available()) {
    uint8_t byte = FPGASerial.read();
    // Look for start marker
    if (!receiving && byte == 0xAA) {
      packet[0] = byte;
      packet_index = 1;
      receiving = true;
    }
    else if (receiving) {
      packet[packet_index++] = byte;
      if (packet_index >= 23 && packet[22] == 0xFF && packet[1] == 0x55) {
        uint32_t cpi_raw = ((uint32_t)packet[2] << 24) |
                           ((uint32_t)packet[3] << 16) |
                           ((uint32_t)packet[4] << 8) |
                           packet[5];
        uint32_t mispred_count = ((uint32_t)packet[6] << 24) |
                                 ((uint32_t)packet[7] << 16) |
                                 ((uint32_t)packet[8] << 8) |
                                 packet[9];
        uint32_t instr_count = ((uint32_t)packet[10] << 24) |
                               ((uint32_t)packet[11] << 16) |
                               ((uint32_t)packet[12] << 8) |
                               packet[13];
        uint32_t branch_count = ((uint32_t)packet[14] << 24) |
                                ((uint32_t)packet[15] << 16) |
                                ((uint32_t)packet[16] << 8) |
                                packet[17];
        uint32_t mispred_rate_raw = ((uint32_t)packet[18] << 24) |
                                    ((uint32_t)packet[19] << 16) |
                                    ((uint32_t)packet[20] << 8) |
                                    packet[21];
        current_cpi = fixedToFloat(cpi_raw);
        current_mispredRate = fixedToFloat(mispred_rate_raw);
        current_branchMispred = mispred_count;
        current_totalInstr = instr_count;
        current_totalBranch = branch_count;

        cpi_history[history_index] = current_cpi;
        mispred_rate_history[history_index] = current_mispredRate;
        history_index = (history_index + 1) % 30;

        receiving = false;
        packet_index = 0;
      }
      else if (packet_index >= 23) {
        receiving = false;
        packet_index = 0;
      }
    }
  }
}

float fixedToFloat(uint32_t fixed_point) {
  int32_t integer_part = fixed_point >> 16;
  uint32_t fractional_part = fixed_point & 0xFFFF;
  return (float)integer_part + ((float)fractional_part / 65536.0);
}
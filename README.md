# Cyber Lab Automation

Automation scripts for deploying and managing a hands-on cybersecurity lab environment, including core infrastructure services such as DNS, DHCP, Wazuh SIEM, monitored endpoints, and supporting Linux network components.

This project focuses on building **repeatable, practical, and security-oriented lab setups** for learning blue-team operations, system administration, and defensive security engineering.

---

## Purpose

The goal of this repository is to provide:

* Practical automation for **cybersecurity learning environments**
* Reproducible deployment of **core lab infrastructure**
* Hands-on experience with **Linux, networking, and monitoring**
* A foundation for **blue-team / SOC skill development**
* A growing collection of **basic → advanced automation** as skills evolve

This repository is designed to grow over time alongside the author’s technical progression.

---

## Included Automation Areas

Current and planned automation may include:

* **DNS infrastructure** (BIND master/slave, zone management, validation)
* **DHCP services** for internal lab networking
* **Wazuh SIEM deployment** (manager, agents, log monitoring)
* **Endpoint configuration** for security monitoring and testing
* **Linux service hardening and configuration**
* **Network lab utilities and troubleshooting tools**
* Future **advanced security automation and integrations**

The scope will expand as new technologies and defensive techniques are learned.

---

## How to Use

1. Clone the repository:

   ```bash
   git clone https://github.com/<your-username>/cyber-lab-automation.git
   cd cyber-lab-automation
   ```

2. **Note:** It is highly recommended to run all scripts inside a virtual lab environment using VMware, VirtualBox, or another virtualization platform. Ensure each VM meets the module requirements (OS version, memory, CPU, network settings) and that network isolation and snapshots are configured to prevent accidental system changes.

3. Choose the automation module you want to run (e.g., DNS, DHCP, Wazuh, endpoints, etc.):

   ```bash
   cd <module-name>/
   ```

4. Review the script **before running**:

   ```bash
   less setup.sh
   ```

5. Execute the script. You have several options:

   * Direct execution in the terminal:

     ```bash
     sudo bash setup.sh
     ```
   * Make the script executable and run:

     ```bash
     chmod +x setup.sh
     ./setup.sh
     ```
   * Run with `sh` if `bash` is not available:

     ```bash
     sudo sh setup.sh
     ```

Each module may include its own documentation and requirements.
Always read module-specific notes before execution.

---

## ⚠️ Lab-Only Usage Notice

This repository is created **strictly for educational, research, and isolated lab environments**.

* Scripts are **not production-hardened**
* Default configurations may **lack enterprise security controls**
* Running in real environments may **cause service disruption or security risk**

> **Do NOT deploy directly in production systems.**

If any component from this repository is considered for real-world use:

> A qualified professional **must review, modify, and secure the scripts** before deployment.

---

## Disclaimer

* Provided for **learning purposes only**
* No guarantee of stability, security, or compatibility
* Infrastructure misconfiguration may disrupt networks or systems
* The author is **not responsible for misuse, damage, or production incidents**

See the **LICENSE** file for full legal terms.

---

## License

Released under the **MIT License**, allowing free use, modification, and distribution with attribution.

---

## Project Growth

This repository will evolve with:

* Improved automation quality
* Additional security tooling
* Better infrastructure architecture
* More advanced blue-team integrations

It represents continuous progress toward **professional cybersecurity engineering practice**.

---

## Author

**Vandoeun Khao**
Cybersecurity student focused on **blue-team, SOC operations, and defensive infrastructure**.

---

## Future Direction

Planned future enhancements may include exploring detection engineering labs, threat simulation environments, log analysis pipelines, security orchestration concepts, and DevSecOps-style automation as skills and project scope expand.

---

⭐ This project documents real learning through **hands-on infrastructure building**, not just theory.

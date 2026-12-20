# Ansible control node in a container: nothing to install on Windows except Docker Desktop.
#   docker build -t awsdp-ansible ansible
FROM python:3.12-slim

# Session Manager plugin: Ansible's aws_ssm connection uses it to reach the server (no SSH).
RUN apt-get update \
 && apt-get install -y --no-install-recommends curl ca-certificates \
 && curl -fsSLo /tmp/smp.deb https://s3.amazonaws.com/session-manager-downloads/plugin/latest/ubuntu_64bit/session-manager-plugin.deb \
 && dpkg -i /tmp/smp.deb \
 && rm -f /tmp/smp.deb \
 && rm -rf /var/lib/apt/lists/*

COPY requirements.txt requirements.yml /tmp/
RUN pip install --no-cache-dir -r /tmp/requirements.txt \
 && ansible-galaxy collection install -r /tmp/requirements.yml -p /usr/share/ansible/collections

# The project folder is mounted at /ansible. Docker Desktop shows Windows folders as world-writable, and
# Ansible ignores an ansible.cfg in a world-writable folder unless it is named explicitly:
ENV ANSIBLE_CONFIG=/ansible/ansible.cfg
WORKDIR /ansible
CMD ["ansible", "--version"]

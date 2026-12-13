FROM ros:lyrical-ros-base

WORKDIR /app

RUN apt-get update && apt-get install -y --no-install-recommends python3-pip \
    && rm -rf /var/lib/apt/lists/*

COPY requirements.txt .
RUN pip3 install --no-cache-dir --break-system-packages --ignore-installed -r requirements.txt

COPY robot_node.py .

CMD ["python3", "robot_node.py"]
